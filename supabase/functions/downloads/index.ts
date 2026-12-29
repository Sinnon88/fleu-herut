// downloads: holt die Download-Zahlen und die Beträge der Käufe aus App Store und Google Play für das Admin-Menü.
//
// Aufruf: POST {} mit dem Anmelde-Token eines Admin-Kontos (Tabelle admin_konten) → { ok: true, neu }
//   neu = true: Es wurde gerade bei mindestens einem Store nachgesehen, das Menü liest dann admin_downloads() noch einmal.
// Die Stores liefern keine Live-Zahlen: Apple stellt einen Tag am nächsten Tag bereit, Google nach etwa 3 bis 7 Tagen.
// Darum fragt die Funktion je Store höchstens alle 3 Stunden nach (nach einem Fehler alle 2 Minuten) und holt fehlende Tage nach.
// Beträge: Apple nennt im Verkaufsbericht Preis und Erlös je Produkt (store_preise), Google die Abrechnung jeder Bestellung
// (store_betraege, gleich nach dem Kauf). Neue Google-Käufe werden bei jedem Aufruf nachgeholt, höchstens BESTELLUNGEN auf einmal.
// Sie liest nur bei Apple und Google und schreibt nur in store_downloads, store_abruf, store_preise und store_betraege.
//
// Secrets (Supabase → Edge Functions → Secrets):
//   APPLE_SALES_KEY     Inhalt der .p8-Datei eines Team-Schlüssels, der nur „Verkauf und Berichte“ darf
//                       (App Store Connect → Benutzer und Zugriffsrechte → Integration → App Store Connect-API)
//   APPLE_SALES_KEY_ID  Schlüssel-ID dazu
//   APPLE_ISSUER_ID     ist schon da (Käufe)
//   GOOGLE_PLAY_KEY     ist schon da (Käufe). Das Dienstkonto braucht in der Play Console zusätzlich die Kontoberechtigung
//                       „App-Informationen ansehen und Bulk-Berichte herunterladen (schreibgeschützt)“,
//                       für die Beträge „Finanzdaten einsehen“ (hat es schon wegen der Käufe)
// Einstellung der Funktion: „Verify JWT“ AUS, die Funktion prüft das Konto selbst.
// Datenbank: supabase/admin-downloads.sql (dort stehen auch die Kennungen in store_abruf), danach supabase/admin-umsatz.sql.
import postgres from 'npm:postgres@3.4.5';

const PAKET = 'shop.bosselstuuv.fleuherut', APPLE_ID = '6844583740';
const START = '2026-12-26';   // Tag der Veröffentlichung in beiden Stores
const TAGE_JE_LAUF = 20;      // so viele fehlende Apple-Tage höchstens auf einmal
const BESTELLUNGEN = 60;       // so viele Google-Bestellungen höchstens auf einmal
const PRODUKTE = ['kluntje_500', 'kluntje_1200', 'kluntje_3500', 'kluntje_8000', 'fleupass', 'fleupass_plus'];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

type Sql = ReturnType<typeof postgres>;
type Preis = { produkt: string; brutto: number; netto: number };
type Tag = { tag: string; neu: number; erneut: number; updates: number };
// Fehler, die das Menü erklären kann: schluessel (Secret oder Kennung fehlt), freigabe (Store lehnt ab), wartet (noch kein Bericht)
class Klar extends Error {}

// ---------- kleine Helfer
// Der genaue Grund steht nur im Protokoll der Funktion. Google unterscheidet „kein Zugriff“ und „Datei gibt es noch nicht“ nicht
// („or it may not exist“): Dann heißt es „wartet“, solange noch gar kein Bericht gelesen werden konnte.
const abgelehnt = async (res: Response) => {
  const text = (await res.text().catch(() => '')).replace(/\s+/g, ' ').slice(0, 500);
  console.warn('downloads abgelehnt', res.status, new URL(res.url || 'https://unbekannt').hostname, text);
  return new Klar(/may not exist/i.test(text) ? 'wartet' : 'freigabe');
};
const b64url = (data: ArrayBuffer | string) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
const pemBytes = (pem: string) =>
  Uint8Array.from(atob(pem.replace(/\\n/g, '\n').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
const plus = (tag: string, n: number) => new Date(Date.parse(tag + 'T00:00:00Z') + n * 86400000).toISOString().slice(0, 10);
const heute = () => new Date().toISOString().slice(0, 10);
const zahl = (v: unknown) => { const n = Math.round(Number(String(v ?? '').replace(/,/g, '').trim())); return Number.isFinite(n) ? n : 0; };   // Apple schreibt Mengen als Dezimalzahl

async function jwt(head: Record<string, unknown>, body: Record<string, unknown>, pem: string, rsa: boolean): Promise<string> {
  const algo = rsa ? { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' } : { name: 'ECDSA', namedCurve: 'P-256' };
  let key: CryptoKey;
  try { key = await crypto.subtle.importKey('pkcs8', pemBytes(pem), algo, false, ['sign']); } catch (_) { throw new Klar('schluessel'); }
  const text = `${b64url(JSON.stringify(head))}.${b64url(JSON.stringify(body))}`;
  const sig = await crypto.subtle.sign(rsa ? 'RSASSA-PKCS1-v1_5' : { name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(text));
  return `${text}.${b64url(sig)}`;
}

// ---------- Apple: Tagesberichte „Verkäufe“
// Produktarten: 1… erster Download, 3… noch einmal geladen, 7… Update. IA… sind Käufe im Spiel.
export function appleZaehlen(tsv: string, tag: string): Tag {
  const zeilen = tsv.split(/\r?\n/).filter((z) => z.trim()).map((z) => z.split('\t'));
  const kopf = (zeilen.shift() ?? []).map((k) => k.trim().toLowerCase());
  const sp = (n: string) => kopf.indexOf(n);
  const art = sp('product type identifier'), menge = sp('units'), app = sp('apple identifier');
  if (art < 0 || menge < 0 || app < 0) throw new Error('Apple: unbekannter Aufbau des Berichts');
  const r = { tag, neu: 0, erneut: 0, updates: 0 }, arten: Record<string, number> = {};
  for (const z of zeilen) {
    if ((z[app] ?? '').trim() !== APPLE_ID) continue;
    const a = (z[art] ?? '').trim(), n = zahl(z[menge]);
    arten[a] = (arten[a] ?? 0) + n;
    if (/^(1|F1)/.test(a)) r.neu += n;
    else if (/^(3|F3)/.test(a)) r.erneut += n;
    else if (/^(7|F7)/.test(a)) r.updates += n;
  }
  console.log('downloads apple', tag, 'Zeilen', zeilen.length, 'je Produktart', JSON.stringify(arten));   // zum Nachprüfen im Protokoll
  return r;
}

// Käufe im Spiel: Preis (mit MwSt.) und Erlös (nach MwSt. und Apples Anteil) je Stück. Nur Euro, Erstattungen (negative Menge) nicht.
export function applePreise(tsv: string): Preis[] {
  const zeilen = tsv.split(/\r?\n/).filter((z) => z.trim()).map((z) => z.split('\t'));
  const kopf = (zeilen.shift() ?? []).map((k) => k.trim().toLowerCase().replace(/ \(per unit\)$/, ''));
  const sp = (n: string) => kopf.indexOf(n);
  const sku = sp('sku'), menge = sp('units'), preis = sp('customer price'), erloes = sp('developer proceeds');
  const w1 = sp('customer currency'), w2 = sp('currency of proceeds');
  if ([sku, menge, preis, erloes, w1, w2].some((i) => i < 0)) { console.warn('downloads apple: keine Preise im Bericht'); return []; }
  const r = new Map<string, Preis>(), geld = (v: unknown) => Number(String(v ?? '').replace(/,/g, '').trim());
  for (const z of zeilen) {
    const produkt = (z[sku] ?? '').trim(), brutto = geld(z[preis]), netto = geld(z[erloes]);
    if (!PRODUKTE.includes(produkt) || !(zahl(z[menge]) > 0) || !(brutto > 0) || !(netto > 0)) continue;
    if ((z[w1] ?? '').trim() !== 'EUR' || (z[w2] ?? '').trim() !== 'EUR') continue;
    r.set(produkt, { produkt, brutto, netto });
  }
  return [...r.values()];
}

async function apple(sql: Sql, kennung: string) {
  const pem = Deno.env.get('APPLE_SALES_KEY') ?? '', kid = (Deno.env.get('APPLE_SALES_KEY_ID') ?? '').trim();
  const iss = (Deno.env.get('APPLE_ISSUER_ID') ?? '').trim();
  if (!pem.trim() || !kid || !iss || !kennung) throw new Klar('schluessel');
  const now = Math.floor(Date.now() / 1000);
  const token = await jwt({ alg: 'ES256', kid, typ: 'JWT' }, { iss, iat: now, exp: now + 900, aud: 'appstoreconnect-v1' }, pem, false);
  const da = new Set((await sql`select tag::text as tag from public.store_downloads where store = 'apple' and kauf`).map((z) => String(z.tag)));
  const offen: string[] = [];
  for (let t = START; t < heute() && offen.length < TAGE_JE_LAUF; t = plus(t, 1)) if (!da.has(t)) offen.push(t);
  for (const tag of offen) {
    const q = new URLSearchParams({
      'filter[frequency]': 'DAILY', 'filter[reportType]': 'SALES', 'filter[reportSubType]': 'SUMMARY',
      'filter[version]': '1_0', 'filter[vendorNumber]': kennung, 'filter[reportDate]': tag,
    });
    const res = await fetch(`https://api.appstoreconnect.apple.com/v1/salesReports?${q}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/a-gzip, application/json' },
    });
    if (res.status === 401 || res.status === 403) throw await abgelehnt(res);
    if (res.status === 404) {   // noch nicht fertig, oder an dem Tag hat niemand geladen
      await res.body?.cancel();
      if (tag <= plus(heute(), -4)) await sql`insert into public.store_downloads (store, tag, kauf) values ('apple', ${tag}::date, true)
        on conflict (store, tag) do update set kauf = true`;   // schon gelesene Downloads bleiben stehen
      continue;
    }
    if (!res.ok) throw new Error(`Apple ${res.status}: ${(await res.text()).slice(0, 150)}`);
    const roh = new Uint8Array(await res.arrayBuffer());
    const text = roh[0] === 0x1f && roh[1] === 0x8b
      ? await new Response(new Blob([roh]).stream().pipeThrough(new DecompressionStream('gzip'))).text()
      : new TextDecoder().decode(roh);
    const t = appleZaehlen(text, tag);
    for (const p of applePreise(text)) await sql`insert into public.store_preise as s (store, produkt, brutto, netto, tag)
      values ('apple', ${p.produkt}, ${p.brutto}, ${p.netto}, ${tag}::date)
      on conflict (store, produkt) do update set brutto = excluded.brutto, netto = excluded.netto, tag = excluded.tag where excluded.tag >= s.tag`;
    await speichern(sql, 'apple', t);
    await sql`update public.store_downloads set kauf = true where store = 'apple' and tag = ${tag}::date`;
  }
}

// ---------- Google: Anmeldung
async function googleToken(recht: string): Promise<string> {
  const raw = Deno.env.get('GOOGLE_PLAY_KEY') ?? '';
  if (!raw) throw new Klar('schluessel');
  let k: { private_key?: string; client_email?: string; private_key_id?: string };
  try { k = JSON.parse(raw); } catch (_) { throw new Klar('schluessel'); }
  if (!k.private_key || !k.client_email) throw new Klar('schluessel');
  const now = Math.floor(Date.now() / 1000);
  const assertion = await jwt({ alg: 'RS256', typ: 'JWT', kid: k.private_key_id }, {
    iss: k.client_email, scope: `https://www.googleapis.com/auth/${recht}`,
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 1800,
  }, k.private_key, true);
  const an = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
  });
  const j = await an.json().catch(() => ({}));
  if (!an.ok || !j.access_token) throw new Error(`Google-Anmeldung ${an.status}`);
  return String(j.access_token);
}

// ---------- Google: Monatsdatei „installs … overview“ im Berichte-Speicher
const csvZeile = (z: string) => [...z.matchAll(/("(?:[^"]|"")*"|[^,]*)(?:,|$)/g)].map((m) => m[1].replace(/^"|"$/g, '').replace(/""/g, '"').trim());
export function googleZaehlen(roh: Uint8Array): Tag[] {
  const art = roh[0] === 0xff && roh[1] === 0xfe ? 'utf-16le' : roh[0] === 0xfe && roh[1] === 0xff ? 'utf-16be' : roh[1] === 0 ? 'utf-16le' : 'utf-8';
  const zeilen = new TextDecoder(art).decode(roh).split(/\r?\n/).filter((z) => z.trim()).map(csvZeile);
  const kopf = (zeilen.shift() ?? []).map((k) => k.toLowerCase());
  const sp = (n: string) => kopf.indexOf(n);
  const tag = sp('date'), paket = sp('package name'), neu = sp('daily user installs'), upd = sp('daily device upgrades');
  if (tag < 0 || neu < 0) throw new Error('Google: unbekannter Aufbau des Berichts');
  return zeilen.filter((z) => /^\d{4}-\d\d-\d\d$/.test(z[tag] ?? '') && z[tag] >= START && (paket < 0 || z[paket] === PAKET))
    .map((z) => ({ tag: z[tag], neu: zahl(z[neu]), erneut: 0, updates: upd < 0 ? 0 : zahl(z[upd]) }));
}

async function google(sql: Sql, kennung: string) {
  if (!kennung) throw new Klar('schluessel');
  const token = await googleToken('devstorage.read_only');
  // ab dem Monat des letzten bekannten Tages, eine Woche zurück: Google bessert die letzten Tage noch nach
  const [{ bis }] = await sql`select max(tag)::text as bis from public.store_downloads where store = 'google'`;
  const ab = bis ? plus(String(bis), -7) : START;
  let wartet: Klar | null = null;
  for (let m = (ab < START ? START : ab).slice(0, 7); m <= heute().slice(0, 7); m = plus(m + '-28', 5).slice(0, 7)) {
    const datei = `stats/installs/installs_${PAKET}_${m.replace('-', '')}_overview.csv`;
    const res = await fetch(`https://storage.googleapis.com/storage/v1/b/${encodeURIComponent(kennung)}/o/${encodeURIComponent(datei)}?alt=media`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (res.status === 401 || res.status === 403) {
      const f = await abgelehnt(res);
      if (f.message !== 'wartet') throw f;
      wartet = f; continue;   // am Monatsanfang fehlt die neue Datei noch ein paar Tage
    }
    if (res.status === 404) { await res.body?.cancel(); continue; }   // für diesen Monat gibt es noch keine Datei
    if (!res.ok) throw new Error(`Google ${res.status}: ${(await res.text()).slice(0, 150)}`);
    for (const t of googleZaehlen(new Uint8Array(await res.arrayBuffer()))) await speichern(sql, 'google', t);
  }
  if (wartet && !bis && !(await sql`select 1 from public.store_downloads where store = 'google' limit 1`).length) throw wartet;
}

// ---------- Google: Abrechnung je Bestellung (Orders API)
// Geldbetrag von Google: ganze Einheiten als Text und Milliardstel. null, wenn er fehlt oder nicht in Euro ist.
export const googleGeld = (g: { currencyCode?: string; units?: string; nanos?: number } | undefined) =>
  g && g.currencyCode === 'EUR' ? Math.round((Number(g.units ?? 0) + Number(g.nanos ?? 0) / 1e9) * 100) / 100 : null;

async function googleBetraege(sql: Sql): Promise<boolean> {
  // zufällige Reihenfolge, damit einzelne Bestellungen ohne Antwort die anderen nicht aufhalten
  const offen = await sql`select k.txn from public.iap_kaeufe k
     where k.store = 'google' and k.umgebung is distinct from 'Sandbox' and k.widerrufen is null and k.txn like 'GPA.%'
       and not exists (select 1 from public.store_betraege b where b.store = 'google' and b.txn = k.txn)
     order by random() limit ${BESTELLUNGEN}`;
  if (!offen.length) return false;
  const token = await googleToken('androidpublisher');
  let neu = 0;
  for (let i = 0; i < offen.length; i += 10) {
    const antworten = await Promise.all(offen.slice(i, i + 10).map(async ({ txn }) => {
      const res = await fetch(`https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PAKET}/orders/${encodeURIComponent(String(txn))}`, {
        headers: { Authorization: `Bearer ${token}` },
      });
      if (!res.ok) { console.warn('downloads Bestellung', res.status, (await res.text()).replace(/\s+/g, ' ').slice(0, 300)); return { status: res.status }; }
      const o = await res.json();
      return { status: 200, txn: String(txn), brutto: googleGeld(o.total), netto: googleGeld(o.developerRevenueInBuyerCurrency), zeit: o.createTime ?? null, stand: o.state };
    }));
    for (const a of antworten) {
      if (a.status !== 200 || a.brutto == null || a.netto == null || a.stand !== 'PROCESSED') continue;
      await sql`insert into public.store_betraege (store, txn, brutto, netto, zeit) values ('google', ${a.txn!}, ${a.brutto}, ${a.netto}, ${a.zeit}::timestamptz)
        on conflict (store, txn) do nothing`;
      neu++;
    }
    if (antworten.every((a) => a.status === 401 || a.status === 403)) break;   // Berechtigung fehlt, der Rest hilft nicht
  }
  console.log('downloads Bestellungen', neu, 'von', offen.length);
  return neu > 0;
}

// ---------- Speichern und Ablauf
async function speichern(sql: Sql, store: string, t: Tag) {
  await sql`insert into public.store_downloads (store, tag, neu, erneut, updates, stand)
    values (${store}, ${t.tag}::date, ${t.neu}, ${t.erneut}, ${t.updates}, now())
    on conflict (store, tag) do update set neu = excluded.neu, erneut = excluded.erneut, updates = excluded.updates, stand = now()`;
}

async function holen(sql: Sql, store: 'apple' | 'google'): Promise<boolean> {
  const dran = await sql`update public.store_abruf set versuch = now()
     where store = ${store} and (versuch is null or versuch < now() - case when fehler is null or fehler = 'wartet' then interval '3 hours' else interval '2 minutes' end)
     returning kennung`;
  if (!dran.length) return false;
  let fehler: string | null = null;
  try { await (store === 'apple' ? apple : google)(sql, String(dran[0].kennung ?? '').trim()); }
  catch (e) {
    fehler = e instanceof Error ? e.message.slice(0, 200) : 'Fehler';
    console.warn('downloads', store, fehler);
  }
  await sql`update public.store_abruf set fehler = ${fehler}, zuletzt = case when ${fehler === null} then now() else zuletzt end where store = ${store}`;
  return true;
}

async function istAdmin(sql: Sql, req: Request): Promise<boolean> {
  const auth = req.headers.get('authorization') ?? '';
  if (!/^Bearer\s+\S+/i.test(auth)) return false;
  const apikey = req.headers.get('apikey') ?? Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const res = await fetch(`${Deno.env.get('SUPABASE_URL')}/auth/v1/user`, { headers: { Authorization: auth, apikey } });
  const u = await res.json().catch(() => null);
  if (!res.ok || !u || !UUID.test(String(u.id))) return false;
  return (await sql`select 1 from public.admin_konten where user_id = ${String(u.id)}::uuid`).length > 0;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ ok: false, fehler: 'nur POST' }, 405);
  const sql = postgres(Deno.env.get('SUPABASE_DB_URL')!, { prepare: false, max: 2 });
  try {
    if (!(await istAdmin(sql, req))) return json({ ok: false, fehler: 'kein_admin' }, 403);
    const [a, g, b] = await Promise.all([holen(sql, 'apple'), holen(sql, 'google'),
      googleBetraege(sql).catch((e) => { console.warn('downloads Bestellungen', e instanceof Error ? e.message : e); return false; })]);
    return json({ ok: true, neu: a || g || b });
  } catch (e) {
    console.error('downloads', e);
    return json({ ok: false, fehler: 'server' }, 500);
  } finally {
    await sql.end({ timeout: 2 });
  }
});
