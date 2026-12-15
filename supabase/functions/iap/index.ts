// iap: prüft Käufe im Spiel (Kluntje-Pakete, Fleu-Pass) direkt bei Apple und bucht sie auf dem Server (v18.29).
//
// Aufrufe:
//  a) aus dem Spiel (mit Anmelde-Token des Spielers):
//       POST { store: 'apple', tx: '<transactionId>', env?: 'Production' | 'Sandbox' }
//       → { ok: true, art: 'kluntje', neu, n, kl }   Kluntje-Paket gutgeschrieben (neu = false: war schon gebucht)
//       → { ok: true, art: 'pass', pass }             Fleu-Pass gesetzt (pass wie my_pass())
//       → { ok: false, fehler }                       z. B. anderes_konto, erstattet, unbekannt
//  b) von Apple (App Store Server Notifications V2): POST { signedPayload }
//       Verlängerung, Kündigung, Upgrade, Ablauf, Erstattung. Der Inhalt der Mitteilung wird nicht geglaubt:
//       die Funktion holt den Kauf mit seiner Nummer selbst noch einmal bei Apple ab.
//
// Secrets (Supabase → Edge Functions → Secrets):
//   APPLE_IAP_KEY     Inhalt der .p8-Datei des „In-App-Kauf“-Schlüssels (App Store Connect → Benutzer und Zugriff
//                     → Integrationen → In-App-Kauf)
//   APPLE_IAP_KEY_ID  Schlüssel-ID dazu
//   APPLE_ISSUER_ID   Issuer-ID (steht auf derselben Seite oben)
// Einstellung der Funktion: „Verify JWT“ AUS – Apple schickt kein Supabase-Token; Spieler prüft die Funktion selbst.
// Datenbank: supabase/kaeufe-v18.29.sql (Funktionen _iap_kluntje, _iap_pass, _iap_widerruf).
import postgres from 'npm:postgres@3.4.5';

const BUNDLE = 'shop.bosselstuuv.fleuherut';
const API: Record<string, string> = {
  Production: 'https://api.storekit.itunes.apple.com',
  Sandbox: 'https://api.storekit-sandbox.itunes.apple.com',
};
const PAKETE = ['kluntje_500', 'kluntje_1200', 'kluntje_3500', 'kluntje_8000'];
const ABOS = ['fleupass', 'fleupass_plus'];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

// ---------- kleine Helfer
const b64url = (data: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
// Inhalt (Mittelteil) eines JWS lesen. Nur für Antworten, die direkt von Apples Server kommen (HTTPS),
// oder um aus einer Mitteilung die Kauf-Nummer zu holen, die danach bei Apple nachgefragt wird.
// deno-lint-ignore no-explicit-any
export const jwsBody = (jws: unknown): any => {
  if (typeof jws !== 'string') return null;
  const part = jws.split('.')[1];
  if (!part) return null;
  try {
    const s = atob(part.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((part.length + 3) % 4));
    return JSON.parse(new TextDecoder().decode(Uint8Array.from(s, (c) => c.charCodeAt(0))));
  } catch (_) { return null; }
};
const ms = (v: unknown) => (typeof v === 'number' && v > 0 ? new Date(v).toISOString() : null);

// ---------- App Store Server API
let tokenCache = { t: '', exp: 0 };
async function appleToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (tokenCache.t && tokenCache.exp - 120 > now) return tokenCache.t;
  const pem = Deno.env.get('APPLE_IAP_KEY') ?? '';
  const kid = (Deno.env.get('APPLE_IAP_KEY_ID') ?? '').trim();
  const iss = (Deno.env.get('APPLE_ISSUER_ID') ?? '').trim();
  if (!pem || !kid || !iss) throw new Error('Secrets APPLE_IAP_KEY / APPLE_IAP_KEY_ID / APPLE_ISSUER_ID fehlen');
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const exp = now + 1200; // höchstens 60 Minuten erlaubt
  const head = b64url(JSON.stringify({ alg: 'ES256', kid, typ: 'JWT' }));
  const body = b64url(JSON.stringify({ iss, iat: now, exp, aud: 'appstoreconnect-v1', bid: BUNDLE }));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(`${head}.${body}`));
  tokenCache = { t: `${head}.${body}.${b64url(sig)}`, exp };
  return tokenCache.t;
}

// GET bei Apple; erst in der angegebenen Umgebung, bei „nicht gefunden“ in der anderen
// (Käufe aus TestFlight und der App-Prüfung liegen in der Sandbox).
// deno-lint-ignore no-explicit-any
async function appleGet(path: string, envHint?: string): Promise<{ env: string; data: any } | null> {
  const order = envHint === 'Sandbox' ? ['Sandbox', 'Production'] : ['Production', 'Sandbox'];
  for (const env of order) {
    const res = await fetch(API[env] + path, { headers: { Authorization: `Bearer ${await appleToken()}` } });
    if (res.status === 404) continue;
    const text = await res.text();
    if (!res.ok) throw new Error(`Apple ${env} ${path}: ${res.status} ${text.slice(0, 300)}`);
    return { env, data: text ? JSON.parse(text) : {} };
  }
  return null;
}

// deno-lint-ignore no-explicit-any
async function appleTransaction(tx: string, envHint?: string): Promise<{ env: string; t: any } | null> {
  const r = await appleGet(`/inApps/v1/transactions/${encodeURIComponent(tx)}`, envHint);
  const t = r && jwsBody(r.data.signedTransactionInfo);
  return t ? { env: r!.env, t } : null;
}

// Aktueller Stand eines Abos (Status der ganzen Abo-Kette, nicht nur der einen Zahlung)
// deno-lint-ignore no-explicit-any
async function appleSubscription(tx: string, orig: string, env: string) {
  const r = await appleGet(`/inApps/v1/subscriptions/${encodeURIComponent(tx)}`, env);
  if (!r) return null;
  // deno-lint-ignore no-explicit-any
  const all = (r.data.data ?? []).flatMap((g: any) => g.lastTransactions ?? []);
  // deno-lint-ignore no-explicit-any
  const item = all.find((x: any) => String(x.originalTransactionId) === String(orig)) ?? all[0];
  if (!item) return null;
  const last = jwsBody(item.signedTransactionInfo), renew = jwsBody(item.signedRenewalInfo) ?? {};
  if (!last) return null;
  // Status: 1 aktiv · 2 abgelaufen · 3 Zahlungsproblem (Apple versucht weiter) · 4 Kulanzzeit · 5 erstattet/widerrufen
  let bis = Number(last.expiresDate) || 0;
  if (item.status === 4 && Number(renew.gracePeriodExpiresDate) > bis) bis = Number(renew.gracePeriodExpiresDate);
  if (item.status === 5 || last.revocationDate) bis = Math.min(bis, Number(last.revocationDate) || Date.now());
  return { env: r.env, last, bis, auto: renew.autoRenewStatus === 1 && item.status !== 5, status: item.status as number };
}

// ---------- Buchen
type Sql = ReturnType<typeof postgres>;

// deno-lint-ignore no-explicit-any
async function apply(sql: Sql, t: any, env: string, uid: string): Promise<Record<string, unknown>> {
  if (t.bundleId !== BUNDLE) return { ok: false, fehler: 'falsche_app' };
  const produkt = String(t.productId ?? '');
  const txn = String(t.transactionId ?? ''), orig = String(t.originalTransactionId ?? txn);

  if (PAKETE.includes(produkt)) {
    if (t.revocationDate) {
      await sql`select public._iap_widerruf('apple', ${txn}, ${ms(t.revocationDate)}::timestamptz)`;
      return { ok: false, fehler: 'erstattet' };
    }
    const [{ r }] = await sql`select public._iap_kluntje(${uid}::uuid, 'apple', ${txn}, ${orig}, ${produkt},
      ${env}, ${ms(t.purchaseDate)}::timestamptz) as r`;
    return { ok: true, art: 'kluntje', ...r };
  }

  if (ABOS.includes(produkt)) {
    const s = await appleSubscription(txn, orig, env);
    if (!s) return { ok: false, fehler: 'abo_unbekannt' };
    const [{ r }] = await sql`select public._iap_pass(${uid}::uuid, 'apple', ${orig}, ${String(s.last.transactionId ?? '')},
      ${String(s.last.productId ?? produkt)}, ${new Date(s.bis).toISOString()}::timestamptz, ${s.auto}, ${s.env},
      ${ms(s.last.purchaseDate)}::timestamptz) as r`;
    if (r && r.fehler) return { ok: false, fehler: r.fehler };
    return { ok: true, art: 'pass', pass: r ? r.pass : null, status: s.status };
  }
  return { ok: false, fehler: 'unbekanntes_produkt' };
}

// Spieler zum Kauf: beim Kauf gibt die App die Konto-Kennung als appAccountToken mit
// deno-lint-ignore no-explicit-any
const tokenUid = (t: any) => {
  const a = String(t.appAccountToken ?? '').toLowerCase();
  return UUID.test(a) ? a : '';
};

async function spieler(req: Request): Promise<string> {
  const auth = req.headers.get('authorization') ?? '';
  if (!/^Bearer\s+\S+/i.test(auth)) return '';
  const apikey = req.headers.get('apikey') ?? Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const res = await fetch(`${Deno.env.get('SUPABASE_URL')}/auth/v1/user`, { headers: { Authorization: auth, apikey } });
  if (!res.ok) return '';
  const u = await res.json().catch(() => null);
  return u && typeof u.id === 'string' && UUID.test(u.id) ? u.id : '';
}

// deno-lint-ignore no-explicit-any
async function vomSpiel(sql: Sql, req: Request, body: any) {
  const uid = await spieler(req);
  if (!uid) return json({ ok: false, fehler: 'nicht_angemeldet' }, 401);
  if (body.store !== 'apple') return json({ ok: false, fehler: 'store' }, 400);
  const tx = String(body.tx ?? '');
  if (!/^\d{1,30}$/.test(tx)) return json({ ok: false, fehler: 'tx' }, 400);
  const a = await appleTransaction(tx, typeof body.env === 'string' ? body.env : undefined);
  if (!a) return json({ ok: false, fehler: 'unbekannt' }, 404);
  const owner = tokenUid(a.t);
  if (owner && owner !== uid) return json({ ok: false, fehler: 'anderes_konto' });
  return json(await apply(sql, a.t, a.env, uid));
}

// deno-lint-ignore no-explicit-any
async function vonApple(sql: Sql, body: any) {
  const n = jwsBody(body.signedPayload);
  if (!n || n.notificationType === 'TEST') return json({ ok: true, test: !!n });
  const d = n.data ?? {};
  if (d.bundleId && d.bundleId !== BUNDLE) return json({ ok: true, fremd: true });
  const hint = jwsBody(d.signedTransactionInfo);
  if (!hint || !hint.transactionId) return json({ ok: true, ohne: n.notificationType });
  const a = await appleTransaction(String(hint.transactionId), d.environment);
  if (!a) return json({ ok: true, unbekannt: true });
  let uid = tokenUid(a.t);
  if (!uid) {
    const orig = String(a.t.originalTransactionId ?? a.t.transactionId);
    const rows = await sql`select user_id from public.fleu_pass where store = 'apple' and orig = ${orig}
      union all select user_id from public.iap_kaeufe where store = 'apple' and (txn = ${String(a.t.transactionId)} or orig = ${orig}) and user_id is not null
      limit 1`;
    uid = rows.length ? String(rows[0].user_id) : '';
  }
  if (!uid) {
    // Kauf ohne bekanntes Konto: Erstattung trotzdem vermerken, sonst nichts zu tun
    if (a.t.revocationDate) await sql`select public._iap_widerruf('apple', ${String(a.t.transactionId)}, ${ms(a.t.revocationDate)}::timestamptz)`;
    return json({ ok: true, konto: false });
  }
  const r = await apply(sql, a.t, a.env, uid);
  console.log('Apple-Mitteilung', n.notificationType, n.subtype ?? '', a.t.productId, JSON.stringify(r));
  return json({ ok: true });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'nur POST' }, 405);
  const body = await req.json().catch(() => ({}));
  const sql = postgres(Deno.env.get('SUPABASE_DB_URL')!, { prepare: false, max: 1 });
  try {
    if (body && typeof body.signedPayload === 'string') return await vonApple(sql, body);
    return await vomSpiel(sql, req, body ?? {});
  } catch (e) {
    console.error('iap', e);
    // 500 → Apple schickt die Mitteilung später noch einmal; das Spiel versucht es beim nächsten Start erneut
    return json({ ok: false, fehler: 'server', text: e instanceof Error ? e.message : String(e) }, 500);
  } finally {
    await sql.end({ timeout: 2 });
  }
});
