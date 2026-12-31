// push: schickt Push-Nachrichten an Handys (18.44). Android über Firebase Cloud Messaging, iPhone direkt über Apple (APNs).
//
// Aufrufe:
//  a) aus der Datenbank (supabase/push.sql), ohne Anmeldung: POST { kauf: <id aus iap_kaeufe> } oder { nachricht: <id aus push_nachrichten> }
//       Dem Aufruf wird nichts geglaubt: Die Funktion liest alles selbst, und jede Meldung geht höchstens einmal raus.
//  b) aus der App, Knopf „Kassen-Sound testen“ in „Mein Konto“: POST { test: '<Token des Handys>' } mit dem Anmelde-Token eines Admin-Kontos
//
// Kauf-Meldung: nur an Admin-Konten, mit Produkt, Listenpreis und Store, aber ohne Spielernamen (läuft über Google).
// Neuigkeiten und Erinnerungen („Vermisst du uns?“, art zurueck, „Du wurdest überholt“, art platz, und „Euer Verein wurde überholt“, art verein): nur an Handys, auf denen der Spieler sie eingeschaltet hat (push_geraete.news).
// Android bekommt reine Datennachrichten, anzeigen tut sie die App selbst (FleuPushService.java), auch wenn sie zu ist.
//
// Secrets: GOOGLE_PLAY_KEY (ist schon da). Das Dienstkonto braucht im Firebase-Projekt die Rolle „Firebase Cloud Messaging API-Administrator“.
//          APNS_KEY (Inhalt der .p8-Datei eines Schlüssels für „Apple Push Notifications service“) und APNS_KEY_ID, nur fürs iPhone.
// Einstellung der Funktion: „Verify JWT“ AUS. Datenbank: supabase/push.sql.
import postgres from 'npm:postgres@3.4.5';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const TEAM = 'J6L4YL248D', BUNDLE = 'shop.bosselstuuv.fleuherut', AUF_EINMAL = 40;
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
const der = (pem: string) => Uint8Array.from(atob(pem.replace(/\\n/g, '\n').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
let cache = { t: '', exp: 0 };
async function googleToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cache.t && cache.exp - 120 > now) return cache.t;
  const k = JSON.parse(Deno.env.get('GOOGLE_PLAY_KEY') ?? '{}');
  if (!k.private_key || !k.client_email) throw new Error('GOOGLE_PLAY_KEY fehlt oder ist unvollständig');
  const key = await crypto.subtle.importKey('pkcs8', der(String(k.private_key)), { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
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

let apnsCache = { t: '', exp: 0 };
async function appleToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (apnsCache.t && apnsCache.exp > now) return apnsCache.t;
  const pem = Deno.env.get('APNS_KEY') ?? '', kid = (Deno.env.get('APNS_KEY_ID') ?? '').trim();
  if (!pem.trim() || !kid) throw new Error('Secrets APNS_KEY und APNS_KEY_ID fehlen');
  const key = await crypto.subtle.importKey('pkcs8', der(pem), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const text = b64url(JSON.stringify({ alg: 'ES256', kid })) + '.' + b64url(JSON.stringify({ iss: TEAM, iat: now }));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(text));
  apnsCache = { t: `${text}.${b64url(sig)}`, exp: now + 2400 };   // Apple will ihn 20 bis 60 Minuten lang wiederverwendet haben
  return apnsCache.t;
}

type Handy = { token: string; art: string };
type Inhalt = { art: 'kauf' | 'neues'; titel: string; text: string; nr: string; bild: string };   // bild: welches Bild die App dazu zeigt (FleuPushService.java)
// Ein Handy, das Google oder Apple nicht mehr kennt (App gelöscht), fliegt aus der Liste und zählt nicht als Fehler.
async function senden(sql: Sql, handys: Handy[], d: Inhalt): Promise<{ n: number; fehl: number; fehler: string }> {
  const [e] = await sql`select projekt from public.push_einstellung`;
  const gruende = new Map<string, number>(), stunden = d.art === 'kauf' ? 24 : d.bild === 'platz' || d.bild === 'verein' ? 1 : 3;   // Neuigkeiten gehen spätestens um 19 Uhr raus, „überholt“ spätestens um 21 Uhr: Wer bis 22 Uhr offline ist, bekommt sie nicht mehr mitten in der Nacht
  const anmeldung: Record<string, string> = {};
  for (const art of new Set(handys.map((h) => h.art))) {
    try {
      if (art === 'android' && !e?.projekt) throw new Error('Firebase ist noch nicht eingetragen (push_einstellung)');
      anmeldung[art] = art === 'ios' ? await appleToken() : await googleToken();
    } catch (x) { gruende.set(x instanceof Error ? x.message : String(x), handys.filter((h) => h.art === art).length); }
  }
  const ruf = (h: Handy) => h.art === 'ios'
    ? fetch(`https://api.push.apple.com/3/device/${encodeURIComponent(h.token)}`, {
      method: 'POST',
      headers: { authorization: `bearer ${anmeldung.ios}`, 'apns-topic': BUNDLE, 'apns-push-type': 'alert', 'apns-priority': '10',
        'apns-expiration': String(Math.floor(Date.now() / 1000) + stunden * 3600), 'content-type': 'application/json' },
      body: JSON.stringify({ aps: { alert: { title: d.titel, body: d.text }, sound: 'default' } }),
    })
    : fetch(`https://fcm.googleapis.com/v1/projects/${e.projekt}/messages:send`, {
      method: 'POST', headers: { Authorization: `Bearer ${anmeldung.android}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message: { token: h.token, data: d, android: { priority: 'HIGH', ttl: `${stunden * 3600}s` } } }),
    });
  let n = 0;
  const weg: string[] = [], schlange = handys.filter((h) => anmeldung[h.art]);
  const eins = async (h: Handy) => {
    for (let versuch = 0; versuch < 3; versuch++) {
      if (versuch) await new Promise((r) => setTimeout(r, 1500 * versuch));
      const res = await ruf(h).catch((x) => new Response(String(x), { status: 503 }));
      const text = await res.text();
      if (res.ok) { n++; return; }
      if (/UNREGISTERED|"Unregistered"|BadDeviceToken|ExpiredToken/.test(text) || res.status === 410) { weg.push(h.token); return; }
      if ((res.status < 500 && res.status !== 429) || versuch === 2) {
        const g = `${h.art} ${res.status} ${text.replace(/\s+/g, ' ').slice(0, 160)}`;
        gruende.set(g, (gruende.get(g) ?? 0) + 1);
        return;
      }
    }
  };
  await Promise.all(Array.from({ length: AUF_EINMAL }, async () => { for (let h = schlange.pop(); h; h = schlange.pop()) await eins(h); }));
  if (weg.length) await sql`delete from public.push_geraete where token = any(${weg})`;
  const fehl = [...gruende.values()].reduce((a, b) => a + b, 0);
  return { n, fehl, fehler: [...gruende].slice(0, 3).map(([g, z]) => `${z}× ${g}`).join(' | ') };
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
  const g = await sql`select g.token, g.art from public.push_geraete g join public.admin_konten a on a.user_id = g.user_id where g.kauf`;
  let r = { n: 0, fehl: 0, fehler: 'kein Handy angemeldet' };
  try {
    // deno-lint-ignore no-explicit-any
    if (g.length) r = await senden(sql, g as any, { art: 'kauf', ...meldung(k as any), nr: String(id), bild: 'kauf' });
  } catch (e) { r = { n: 0, fehl: g.length, fehler: e instanceof Error ? e.message : String(e) }; }
  await sql`update public.push_gesendet set n = ${r.n}, fehler = ${r.fehler || null} where kauf = ${id}`;
  if (r.fehler) console.warn('push Kauf', id, r.fehler);
  return json({ ok: true });   // Einzelheiten nur in push_gesendet, der Aufruf ist offen
}

async function nachricht(sql: Sql, id: number) {
  const [m] = await sql`update public.push_nachrichten set begonnen = now()
    where id = ${id} and begonnen is null and faellig <= now() and faellig > now() - interval '1 hour' returning titel, text, nur, art`;
  if (!m) return json({ ok: false, fehler: 'unbekannt' }, 404);
  const g = m.art === 'platz' || m.art === 'shop' ? await sql`select token, art from public.push_geraete where user_id = ${m.nur} and news`
    : m.nur ? await sql`select token, art from public.push_geraete where user_id = ${m.nur}`
    : m.art === 'zurueck' ? await sql`select g.token, g.art from public.push_geraete g join public.push_erinnerung e on e.user_id = g.user_id where g.news and e.nachricht = ${id}`
    : m.art === 'verein' ? await sql`select g.token, g.art from public.push_geraete g join public.push_verein_an a on a.user_id = g.user_id where g.news and a.nachricht = ${id}`
    : await sql`select token, art from public.push_geraete where news`;
  let r = { n: 0, fehl: 0, fehler: '' };
  try {
    // deno-lint-ignore no-explicit-any
    if (g.length) r = await senden(sql, g as any, { art: 'neues', titel: m.titel, text: m.text, nr: String(id), bild: m.art });
  } catch (e) { r = { n: 0, fehl: g.length, fehler: e instanceof Error ? e.message : String(e) }; }
  await sql`update public.push_nachrichten set fertig = now(), n = ${r.n}, fehl = ${r.fehl}, fehler = ${r.fehler || null} where id = ${id}`;
  console.log('push Nachricht', id, JSON.stringify(r));
  return json({ ok: true });
}

async function test(sql: Sql, req: Request, token: string) {
  const auth = req.headers.get('authorization') ?? '';
  const apikey = req.headers.get('apikey') ?? Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const res = await fetch(`${Deno.env.get('SUPABASE_URL')}/auth/v1/user`, { headers: { Authorization: auth, apikey } });
  const u = res.ok ? await res.json().catch(() => null) : null;
  if (!u || !UUID.test(String(u.id))) return json({ ok: false, fehler: 'nicht_angemeldet' }, 401);
  const g = await sql`select g.token, g.art from public.push_geraete g join public.admin_konten a on a.user_id = g.user_id
    where g.user_id = ${u.id}::uuid and g.token = ${token}`;
  if (!g.length) return json({ ok: false, fehler: 'kein_handy' }, 403);
  // deno-lint-ignore no-explicit-any
  const r = await senden(sql, g as any, { art: 'kauf', titel: 'Katsching! Das ist ein Test', text: 'So klingt es, wenn jemand etwas kauft', nr: '0', bild: 'kauf' });
  return json({ ok: r.n > 0, fehler: r.fehler || undefined });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'nur POST' }, 405);
  const body = await req.json().catch(() => null) ?? {};
  const nr = (x: unknown) => (Number.isSafeInteger(x) && (x as number) > 0 ? x as number : 0);
  const istTest = typeof body.test === 'string' && body.test.length < 4097;
  if (!istTest && !nr(body.kauf) && !nr(body.nachricht)) return json({ ok: false, fehler: 'args' }, 400);
  const sql = postgres(Deno.env.get('SUPABASE_DB_URL')!, { prepare: false, max: 1 });
  try {
    return istTest ? await test(sql, req, body.test) : nr(body.kauf) ? await kaufMelden(sql, body.kauf) : await nachricht(sql, body.nachricht);
  } catch (e) {
    console.error('push', e);
    return json({ ok: false, fehler: 'server' }, 500);
  } finally {
    await sql.end({ timeout: 2 });
  }
});
