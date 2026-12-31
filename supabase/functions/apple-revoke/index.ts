// apple-revoke: widerruft beim Löschen eines Kontos die Verbindung "Mit Apple anmelden"
// (App-Store-Regel 5.1.1(v)).
// Aufruf aus der App (index.html, appleRevoke): POST /functions/v1/apple-revoke  { code }
// Nur mit dem Anmelde-Token eines Spielers, sonst 401. Das Token prüft die Funktion selbst.
// Secrets: APPLE_SIGNIN_KEY (Inhalt der .p8-Datei), APPLE_SIGNIN_KEY_ID (Key ID)
import { createClient } from 'npm:@supabase/supabase-js@2.49.4';

const TEAM_ID = 'J6L4YL248D';
const CLIENT_ID = 'shop.bosselstuuv.fleuherut';

// Erlaubte Herkunft: die Webseite und die iPhone-App (nur sie ruft die Funktion auf, ihre Seiten liegen unter capacitor://localhost)
const SEITE = 'https://spiel.bosselstuuv.de';
const HERKUNFT = [SEITE, 'capacitor://localhost'];
const cors = (req: Request) => {
  const o = req.headers.get('origin') ?? '';
  return {
    'Access-Control-Allow-Origin': HERKUNFT.includes(o) ? o : SEITE,
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Vary': 'Origin',
  };
};

// Ist jemand angemeldet? Fragt den Anmelde-Server, ein erfundenes oder abgelaufenes Token zählt nicht.
async function angemeldet(req: Request): Promise<boolean> {
  const token = /^Bearer\s+(\S+)$/i.exec(req.headers.get('authorization') ?? '')?.[1];
  if (!token) return false;
  const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await supabase.auth.getUser(token);
  return !error && !!data.user;
}

const b64url = (data: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};

// Client-Secret für Apple: ein mit dem .p8-Schlüssel signiertes JWT (ES256), 5 Minuten gültig
async function clientSecret(): Promise<string> {
  const pem = Deno.env.get('APPLE_SIGNIN_KEY') ?? '';
  const kid = (Deno.env.get('APPLE_SIGNIN_KEY_ID') ?? '').trim();
  if (!pem || !kid) throw new Error('APPLE_SIGNIN_KEY / APPLE_SIGNIN_KEY_ID fehlen');
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: 'ES256', kid }));
  const body = b64url(JSON.stringify({ iss: TEAM_ID, iat: now, exp: now + 300, aud: 'https://appleid.apple.com', sub: CLIENT_ID }));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(`${head}.${body}`));
  return `${head}.${body}.${b64url(sig)}`;
}

async function apple(path: 'token' | 'revoke', params: Record<string, string>) {
  const res = await fetch(`https://appleid.apple.com/auth/${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams(params),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`Apple ${path}: ${res.status} ${text}`);
  return text ? JSON.parse(text) : {};
}

Deno.serve(async (req) => {
  const headers = cors(req);
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { ...headers, 'Content-Type': 'application/json' } });
  if (req.method === 'OPTIONS') return new Response('ok', { headers });
  if (req.method !== 'POST') return json({ error: 'nur POST' }, 405);
  try {
    if (!(await angemeldet(req))) return json({ error: 'nicht angemeldet' }, 401);
    const { code } = await req.json().catch(() => ({}));
    if (!code || typeof code !== 'string') return json({ error: 'code fehlt' }, 400);
    const base = { client_id: CLIENT_ID, client_secret: await clientSecret() };
    // 1. Autorisierungscode bei Apple gegen ein Token tauschen
    const tok = await apple('token', { ...base, grant_type: 'authorization_code', code });
    const token = tok.refresh_token ?? tok.access_token;
    if (!token) throw new Error('Apple hat kein Token geliefert');
    // 2. Token widerrufen – damit ist die App vom Apple-Konto getrennt
    await apple('revoke', { ...base, token, token_type_hint: tok.refresh_token ? 'refresh_token' : 'access_token' });
    return json({ ok: true });
  } catch (e) {
    console.error(e);
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});
