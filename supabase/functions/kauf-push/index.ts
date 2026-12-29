// kauf-push: meldet einen Kauf mit Kassen-Sound auf den Android-Handys, auf denen ein Admin-Konto angemeldet ist (18.44).
//
// Aufrufe:
//  a) vom Auslöser in der Datenbank (supabase/kauf-push.sql): POST { kauf: <id aus iap_kaeufe> }
//       Dem Aufruf wird nichts geglaubt: Die Funktion liest den Kauf selbst, und jeder Kauf wird höchstens einmal gemeldet.
//  b) aus der App, Knopf „Testen“ in „Mein Konto“: POST { test: '<Token des Handys>' } mit dem Anmelde-Token eines Admin-Kontos
//
// Die Meldung nennt Produkt, Listenpreis und Store, aber nicht den Spieler: Sie läuft über Google (Firebase Cloud Messaging).
// Es ist eine reine Datennachricht, anzeigen tut sie die App selbst (FleuPushService.java), auch wenn sie zu ist.
//
// Secret: GOOGLE_PLAY_KEY (ist schon da). Das Dienstkonto braucht im Firebase-Projekt die Rolle „Firebase Cloud Messaging API-Administrator“.
// Einstellung der Funktion: „Verify JWT“ AUS. Datenbank: supabase/kauf-push.sql.
import postgres from 'npm:postgres@3.4.5';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
type Sql = ReturnType<typeof postgres>;

// Listenpreise in Deutschland, wie IAP_PACKS und IAP_SUBS in index.html
const PRODUKTE: Record<string, [string, string]> = {
  kluntje_500: ['500 Kluntje', '0,99 €'], kluntje_1200: ['1.200 Kluntje', '1,99 €'],
  kluntje_3500: ['3.500 Kluntje', '4,99 €'], kluntje_8000: ['8.000 Kluntje', '9,99 €'],
  fleupass: ['Fleu-Pass', '0,99 €'], fleupass_plus: ['Fleu-Pass Plus', '1,99 €'],
};
export function meldung(k: { produkt: string; store: string; umgebung: string | null; wieder: boolean }) {
  const [name, preis] = PRODUKTE[k.produkt] ?? [k.produkt, ''];
  const wo = k.store === 'apple' ? 'App Store' : 'Google Play';
  return {
    titel: (k.umgebung === 'Sandbox' ? 'Testkauf: ' : 'Katsching! ') + name,
    text: [preis, k.wieder ? 'Abo verlängert' : '', wo].filter(Boolean).join(' · '),
  };
}

const b64url = (data: ArrayBuffer | string) => {
  let s = '';
  for (const b of typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
let cache = { t: '', exp: 0 };
async function googleToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cache.t && cache.exp - 120 > now) return cache.t;
  const k = JSON.parse(Deno.env.get('GOOGLE_PLAY_KEY') ?? '{}');
  if (!k.private_key || !k.client_email) throw new Error('GOOGLE_PLAY_KEY fehlt oder ist unvollständig');
  const der = Uint8Array.from(atob(String(k.private_key).replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const text = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT', kid: k.private_key_id })) + '.' + b64url(JSON.stringify({
    iss: k.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }));
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(text));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${text}.${b64url(sig)}` }),
  });
  const j = await res.json().catch(() => ({}));
  if (!res.ok || !j.access_token) throw new Error(`Google-Anmeldung ${res.status}: ${JSON.stringify(j).slice(0, 200)}`);
  cache = { t: j.access_token, exp: now + Number(j.expires_in || 3600) };
  return cache.t;
}

// An jedes Handy einzeln. Ein Handy, das Google nicht mehr kennt (App gelöscht), fliegt aus der Liste.
async function senden(sql: Sql, tokens: string[], data: Record<string, string>): Promise<{ n: number; fehler: string }> {
  const [f] = await sql`select projekt from public.push_firebase`;
  if (!f) return { n: 0, fehler: 'Firebase ist noch nicht eingetragen (push_firebase)' };
  const auth = await googleToken();
  let n = 0;
  const fehler: string[] = [];
  await Promise.all(tokens.map(async (token) => {
    for (let versuch = 0; versuch < 3; versuch++) {
      if (versuch) await new Promise((r) => setTimeout(r, 1500 * versuch));
      const res = await fetch(`https://fcm.googleapis.com/v1/projects/${f.projekt}/messages:send`, {
        method: 'POST', headers: { Authorization: `Bearer ${auth}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: { token, data, android: { priority: 'HIGH', ttl: '86400s' } } }),
      }).catch((e) => new Response(String(e), { status: 503 }));
      const text = await res.text();
      if (res.ok) { n++; return; }
      if (/UNREGISTERED/.test(text)) { await sql`delete from public.push_geraete where token = ${token}`; fehler.push('Handy abgemeldet'); return; }
      if ((res.status < 500 && res.status !== 429) || versuch === 2) { fehler.push(`${res.status} ${text.replace(/\s+/g, ' ').slice(0, 200)}`); return; }
    }
  }));
  return { n, fehler: fehler.join(' | ') };
}

async function kaufMelden(sql: Sql, id: number) {
  const [k] = await sql`select k.produkt, k.store, k.umgebung,
      k.kl = 0 and exists (select 1 from public.iap_kaeufe v where v.store = k.store and v.orig = k.orig and v.produkt = k.produkt and v.id < k.id) as wieder
    from public.iap_kaeufe k
    where k.id = ${id} and k.erstellt > now() - interval '1 day'
      and (k.umgebung is distinct from 'Sandbox' or exists (select 1 from public.admin_konten a where a.user_id = k.user_id))`;
  if (!k) return json({ ok: false, fehler: 'unbekannt' }, 404);
  const neu = await sql`insert into public.push_gesendet (kauf) values (${id}) on conflict (kauf) do nothing returning kauf`;
  if (!neu.length) return json({ ok: true, schon: true });
  const g = await sql`select g.token from public.push_geraete g join public.admin_konten a on a.user_id = g.user_id`;
  let r = { n: 0, fehler: 'kein Handy angemeldet' };
  try {
    // deno-lint-ignore no-explicit-any
    if (g.length) r = await senden(sql, g.map((x) => String(x.token)), { ...meldung(k as any), nr: String(id) });
  } catch (e) { r = { n: 0, fehler: e instanceof Error ? e.message : String(e) }; }
  await sql`update public.push_gesendet set n = ${r.n}, fehler = ${r.fehler || null} where kauf = ${id}`;
  if (r.fehler) console.warn('kauf-push', id, r.fehler);
  return json({ ok: true });   // Einzelheiten nur in push_gesendet, der Aufruf ist offen
}

async function test(sql: Sql, req: Request, token: string) {
  const auth = req.headers.get('authorization') ?? '';
  const apikey = req.headers.get('apikey') ?? Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const res = await fetch(`${Deno.env.get('SUPABASE_URL')}/auth/v1/user`, { headers: { Authorization: auth, apikey } });
  const u = res.ok ? await res.json().catch(() => null) : null;
  if (!u || !UUID.test(String(u.id))) return json({ ok: false, fehler: 'nicht_angemeldet' }, 401);
  const g = await sql`select g.token from public.push_geraete g join public.admin_konten a on a.user_id = g.user_id
    where g.user_id = ${u.id}::uuid and g.token = ${token}`;
  if (!g.length) return json({ ok: false, fehler: 'kein_handy' }, 403);
  const r = await senden(sql, [token], { titel: 'Katsching! Das ist ein Test', text: 'So klingt es, wenn jemand etwas kauft', nr: '0' });
  return json({ ok: r.n > 0, fehler: r.fehler || undefined });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'nur POST' }, 405);
  const body = await req.json().catch(() => null) ?? {};
  const istTest = typeof body.test === 'string' && body.test.length < 4097;
  if (!istTest && !(Number.isSafeInteger(body.kauf) && body.kauf > 0)) return json({ ok: false, fehler: 'args' }, 400);
  const sql = postgres(Deno.env.get('SUPABASE_DB_URL')!, { prepare: false, max: 1 });
  try {
    return istTest ? await test(sql, req, body.test) : await kaufMelden(sql, body.kauf);
  } catch (e) {
    console.error('kauf-push', e);
    return json({ ok: false, fehler: 'server' }, 500);
  } finally {
    await sql.end({ timeout: 2 });
  }
});
