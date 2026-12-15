// iap: prüft Käufe im Spiel (Kluntje-Pakete, Fleu-Pass) direkt bei Apple bzw. Google und bucht sie auf dem Server
// (v18.29 Apple, v18.30 Google Play).
//
// Aufrufe:
//  a) aus dem Spiel (mit Anmelde-Token des Spielers):
//       POST { store: 'apple', tx: '<transactionId>', env?: 'Production' | 'Sandbox' }
//       POST { store: 'google', tx: '<purchaseToken>', id: '<Produkt>' }
//       → { ok: true, art: 'kluntje', neu, n, kl }   Kluntje-Paket gutgeschrieben (neu = false: war schon gebucht)
//       → { ok: true, art: 'pass', pass }             Fleu-Pass gesetzt (pass wie my_pass())
//       → { ok: false, fehler }                       z. B. anderes_konto, erstattet, unbekannt, ausstehend
//  b) von Apple (App Store Server Notifications V2): POST { signedPayload }
//       Verlängerung, Kündigung, Upgrade, Ablauf, Erstattung. Der Inhalt der Mitteilung wird nicht geglaubt:
//       die Funktion holt den Kauf mit seiner Nummer selbst noch einmal bei Apple ab.
//  c) Abgleich mit Google (stündlich per pg_cron, siehe supabase/kaeufe-v18.30.sql): POST { sync: 'google' }
//       Abos, die bald ablaufen, bei Google nachfragen (Verlängerung, Kündigung, Ablauf) und Erstattungen
//       der letzten Tage (Voided Purchases API) verbuchen. Höchstens alle 20 Minuten; liest nur bei Google nach.
//
// Secrets (Supabase → Edge Functions → Secrets):
//   APPLE_IAP_KEY     Inhalt der .p8-Datei des „In-App-Kauf“-Schlüssels (App Store Connect → Benutzer und Zugriff
//                     → Integrationen → In-App-Kauf)
//   APPLE_IAP_KEY_ID  Schlüssel-ID dazu
//   APPLE_ISSUER_ID   Issuer-ID (steht auf derselben Seite oben)
//   GOOGLE_PLAY_KEY   JSON-Schlüssel des Dienstkontos iap-server@fleu-herut-play.iam.gserviceaccount.com
//                     (Google Cloud → Dienstkonten → Schlüssel; in der Play Console mit „Finanzdaten einsehen“
//                     und „Bestellungen und Abos verwalten“ berechtigt)
// Einstellung der Funktion: „Verify JWT“ AUS – Apple/pg_cron schicken kein Supabase-Token; Spieler prüft die Funktion selbst.
// Datenbank: supabase/kaeufe-v18.29.sql (Funktionen _iap_kluntje, _iap_pass, _iap_widerruf) + kaeufe-v18.30.sql.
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


type Sql = ReturnType<typeof postgres>;

// ---------- Google Play Developer API
const GAPI = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${BUNDLE}`;
let gCache = { t: '', exp: 0 };
async function googleToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (gCache.t && gCache.exp - 120 > now) return gCache.t;
  const raw = Deno.env.get('GOOGLE_PLAY_KEY') ?? '';
  if (!raw) throw new Error('Secret GOOGLE_PLAY_KEY fehlt');
  // deno-lint-ignore no-explicit-any
  let k: any;
  try { k = JSON.parse(raw); } catch (_) { throw new Error('GOOGLE_PLAY_KEY ist kein gültiges JSON'); }
  if (!k.private_key || !k.client_email) throw new Error('GOOGLE_PLAY_KEY: private_key/client_email fehlen');
  const der = Uint8Array.from(atob(String(k.private_key).replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const head = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT', kid: k.private_key_id }));
  const body = b64url(JSON.stringify({
    iss: k.client_email, scope: 'https://www.googleapis.com/auth/androidpublisher',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }));
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${head}.${body}`));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${body}.${b64url(sig)}` }),
  });
  const j = await res.json().catch(() => ({}));
  if (!res.ok || !j.access_token) throw new Error(`Google-Anmeldung ${res.status}: ${JSON.stringify(j).slice(0, 200)}`);
  gCache = { t: j.access_token, exp: now + Number(j.expires_in || 3600) };
  return gCache.t;
}

// deno-lint-ignore no-explicit-any
async function gReq(method: string, path: string, body?: unknown): Promise<{ status: number; data: any }> {
  const res = await fetch(GAPI + path, {
    method,
    headers: { Authorization: `Bearer ${await googleToken()}`, ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}) },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let data = {};
  try { data = text ? JSON.parse(text) : {}; } catch (_) { data = { text: text.slice(0, 300) }; }
  return { status: res.status, data };
}
const gGone = (st: number) => st === 400 || st === 404 || st === 410;   // Token falsch, unbekannt oder zu alt
const gFail = (what: string, r: { status: number; data: unknown }) => new Error(`Google ${what}: ${r.status} ${JSON.stringify(r.data).slice(0, 300)}`);
const GTOKEN = /^[A-Za-z0-9._-]{10,1000}$/;
const enc = encodeURIComponent;

// Kluntje-Paket (Einmalkauf, Verbrauchsgut)
// deno-lint-ignore no-explicit-any
async function googlePack(sql: Sql, uid: string, id: string, token: string): Promise<Record<string, any>> {
  const r = await gReq('GET', `/purchases/products/${enc(id)}/tokens/${enc(token)}`);
  if (gGone(r.status)) return { ok: false, fehler: 'unbekannt', http: 404 };
  if (r.status >= 300) throw gFail('Paket', r);
  const p = r.data;
  const owner = String(p.obfuscatedExternalAccountId ?? '').toLowerCase();
  if (UUID.test(owner) && owner !== uid) return { ok: false, fehler: 'anderes_konto' };
  const txn = String(p.orderId || token);
  const env = p.purchaseType === 0 ? 'Sandbox' : 'Production';   // 0 = Testkauf (Lizenztester)
  if (p.purchaseState === 2) return { ok: false, fehler: 'ausstehend' };
  if (p.purchaseState === 1) {   // storniert/erstattet
    await sql`select public._iap_widerruf('google', ${txn}, now())`;
    return { ok: false, fehler: 'erstattet' };
  }
  const [{ r: x }] = await sql`select public._iap_kluntje(${uid}::uuid, 'google', ${txn}, ${token}, ${id}, ${env},
    ${ms(Number(p.purchaseTimeMillis))}::timestamptz) as r`;
  // verbrauchen: Paket ist wieder kaufbar und Google erstattet nicht automatisch (sonst nach 3 Tagen)
  if (p.consumptionState === 0) {
    const c = await gReq('POST', `/purchases/products/${enc(id)}/tokens/${enc(token)}:consume`).catch(() => null);
    if (c && c.status >= 300) console.warn('Google consume', c.status, JSON.stringify(c.data).slice(0, 200));
  }
  return { ok: true, art: 'kluntje', ...x };
}

// Fleu-Pass (Abo). uid = Spieler aus der App; beim Abgleich (uid leer) der Besitzer aus fleu_pass
// deno-lint-ignore no-explicit-any
async function googleSub(sql: Sql, uid: string, token: string): Promise<Record<string, any>> {
  const r = await gReq('GET', `/purchases/subscriptionsv2/tokens/${enc(token)}`);
  if (gGone(r.status)) return { ok: false, fehler: 'unbekannt', http: 404 };
  if (r.status >= 300) throw gFail('Abo', r);
  const p = r.data;
  // deno-lint-ignore no-explicit-any
  const items: any[] = (p.lineItems ?? []).filter((x: any) => ABOS.includes(String(x.productId)));
  if (!items.length) return { ok: false, fehler: 'unbekanntes_produkt' };
  const item = items.reduce((a, b) => (Date.parse(b.expiryTime ?? '') > Date.parse(a.expiryTime ?? '') ? b : a));
  const produkt = String(item.productId);
  const owner = String(p.externalAccountIdentifiers?.obfuscatedExternalAccountId ?? '').toLowerCase();
  if (uid && UUID.test(owner) && owner !== uid) return { ok: false, fehler: 'anderes_konto' };
  if (!uid) uid = UUID.test(owner) ? owner : '';
  if (!uid) {
    const rows = await sql`select user_id from public.fleu_pass where store = 'google' and orig = ${token} limit 1`;
    uid = rows.length ? String(rows[0].user_id) : '';
  }
  if (!uid) return { ok: false, fehler: 'kein_konto' };
  const state = String(p.subscriptionState ?? '');
  if (state === 'SUBSCRIPTION_STATE_PENDING') return { ok: false, fehler: 'ausstehend' };
  let bis = Date.parse(item.expiryTime ?? '') || 0;
  // Ohne Zugang: angehalten, pausiert, abgelaufen, Kauf abgebrochen
  if (!['SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD', 'SUBSCRIPTION_STATE_CANCELED'].includes(state)) bis = Math.min(bis, Date.now());
  const auto = !!item.autoRenewingPlan?.autoRenewEnabled && ['SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD'].includes(state);
  const env = p.testPurchase ? 'Sandbox' : 'Production';
  const txn = String(p.latestOrderId || item.latestSuccessfulOrderId || '');
  // Wechsel Fleu-Pass ↔ Plus bzw. erneutes Abo: Google gibt ein neues Token und verweist auf das alte
  if (p.linkedPurchaseToken) {
    await sql`update public.fleu_pass set orig = ${token}, geaendert = now()
       where store = 'google' and orig = ${String(p.linkedPurchaseToken)} and user_id = ${uid}::uuid
         and not exists (select 1 from public.fleu_pass where store = 'google' and orig = ${token})`;
  }
  const [{ r: x }] = await sql`select public._iap_pass(${uid}::uuid, 'google', ${token}, ${txn}, ${produkt},
    ${new Date(bis || Date.now()).toISOString()}::timestamptz, ${auto}, ${env}, ${p.startTime ?? null}::timestamptz) as r`;
  if (x && x.fehler) return { ok: false, fehler: x.fehler };
  // bestätigen (sonst erstattet Google nach 3 Tagen automatisch)
  if (p.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING' && bis > Date.now()) {
    const a = await gReq('POST', `/purchases/subscriptions/${enc(produkt)}/tokens/${enc(token)}:acknowledge`, {}).catch(() => null);
    if (a && a.status >= 300) console.warn('Google acknowledge', a.status, JSON.stringify(a.data).slice(0, 200));
  }
  return { ok: true, art: 'pass', pass: x ? x.pass : null, status: state };
}

// Stündlicher Abgleich (pg_cron): Abos kurz vor/nach Ablauf und Erstattungen der letzten Tage
async function syncGoogle(sql: Sql) {
  const go = await sql`insert into public.iap_sync (name, lauf) values ('google', now())
    on conflict (name) do update set lauf = now() where public.iap_sync.lauf < now() - interval '20 minutes'
    returning name`;
  if (!go.length) return json({ ok: true, spaeter: true });
  let abos = 0, erstattet = 0, fehler = 0;
  const due = await sql`select user_id, orig from public.fleu_pass
     where store = 'google' and bis < now() + interval '1 day' and bis > now() - interval '10 days'
     order by bis limit 200`;
  for (const row of due) {
    try { await googleSub(sql, String(row.user_id), String(row.orig)); abos++; }
    catch (e) { fehler++; console.warn('Abgleich Abo', e instanceof Error ? e.message : e); }
  }
  // Erstattungen/Rückbuchungen (Einmalkäufe und Abos) der letzten 3 Tage
  let page = '';
  for (let i = 0; i < 5; i++) {
    const q = `?type=1&maxResults=1000&startTime=${Date.now() - 3 * 86400000}${page ? `&token=${enc(page)}` : ''}`;
    const r = await gReq('GET', `/purchases/voidedpurchases${q}`);
    if (r.status >= 300) throw gFail('Erstattungen', r);
    // deno-lint-ignore no-explicit-any
    for (const v of (r.data.voidedPurchases ?? []) as any[]) {
      const order = String(v.orderId ?? ''), token = String(v.purchaseToken ?? '');
      if (order) {
        const [{ r: w }] = await sql`select public._iap_widerruf('google', ${order}, ${ms(Number(v.voidedTimeMillis))}::timestamptz) as r`;
        if (w && w.neu) erstattet++;
      }
      // Abo: Stand neu holen (Pass endet ggf. sofort)
      if (token) {
        const pass = await sql`select user_id from public.fleu_pass where store = 'google' and orig = ${token} limit 1`;
        if (pass.length) { try { await googleSub(sql, String(pass[0].user_id), token); } catch (_) { fehler++; } }
      }
    }
    page = r.data.tokenPagination?.nextPageToken ?? '';
    if (!page) break;
  }
  console.log('Google-Abgleich', JSON.stringify({ abos, erstattet, fehler }));
  return json({ ok: true, abos, erstattet, fehler });
}

// ---------- Buchen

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
  if (body.store === 'google') {
    const tok = String(body.tx ?? ''), id = String(body.id ?? '');
    if (!GTOKEN.test(tok)) return json({ ok: false, fehler: 'tx' }, 400);
    const r = PAKETE.includes(id) ? await googlePack(sql, uid, id, tok)
      : ABOS.includes(id) ? await googleSub(sql, uid, tok)
      : { ok: false, fehler: 'unbekanntes_produkt' };
    const http = Number(r.http) || 200;
    delete r.http;
    return json(r, http);
  }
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
    if (body && body.sync === 'google') return await syncGoogle(sql);
    return await vomSpiel(sql, req, body ?? {});
  } catch (e) {
    console.error('iap', e);
    // 500 → Apple schickt die Mitteilung später noch einmal; das Spiel versucht es beim nächsten Start erneut,
    //       der Google-Abgleich beim nächsten Lauf
    return json({ ok: false, fehler: 'server', text: e instanceof Error ? e.message : String(e) }, 500);
  } finally {
    await sql.end({ timeout: 2 });
  }
});
