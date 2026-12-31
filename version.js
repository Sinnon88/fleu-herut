/* Fleu herut! – welche Fassung im Browser läuft (Admin-Menü, Seite „App-Version“).
   Die neueste Fassung liegt immer in index.html, ältere in versionen/NUMMER/. Der Server sagt mit web_fassung(), welche live ist: '' = immer die neueste.
   Läuft nur im Browser, nie in den Apps. Ohne Antwort vom Server bleibt es bei der zuletzt bekannten Fassung, sonst startet die neueste.
   Nur auf diesem Gerät testen: ?test=neu, ?test=18.41, beenden mit ?test=aus. */
(function () {
  const M = /^(.*\/)versionen\/(\d{1,3}\.\d{1,3})\/(index\.html)?$/.exec(location.pathname), ORT = M ? M[1] : location.pathname.replace(/[^/]*$/, ''), hier = M ? M[2] : '';
  const Q = new URLSearchParams(location.search), lokal = /^(localhost|127\.0\.0\.1)$/.test(location.hostname), S = lokal && Q.get('supa');
  const SUPA = { url: S && /^https?:\/\/[\w.:-]+$/.test(S) ? S : 'https://viumdieisapdmcgwribj.supabase.co', key: 'sb_publishable_WiUbYTXuzmnWjtt9E2VbTA_JeA2DInb' };
  const lies = k => { try { return localStorage.getItem('fleu_' + k); } catch (e) { return null; } }, merk = (k, v) => { try { if (v == null) localStorage.removeItem('fleu_' + k); else localStorage.setItem('fleu_' + k, v); } catch (e) { /* gesperrt: geht auch ohne */ } };

  // Inhaltsrichtlinie: Das Spiel lädt und verbindet nur, was hier steht. GitHub Pages kann keine eigenen Header senden, darum als meta. Neue fremde Adressen im Spiel hier ergänzen.
  const csp = document.createElement('meta'); csp.httpEquiv = 'Content-Security-Policy';
  csp.content = ["default-src 'self'", "script-src 'self' 'unsafe-inline'", "style-src 'self' 'unsafe-inline'", "font-src 'self' data:", `img-src 'self' data: blob: ${SUPA.url}`, "media-src 'self' data: blob:",
    `connect-src 'self' ${SUPA.url} ${SUPA.url.replace(/^http/, 'ws')} wss://broker.emqx.io:8084 wss://broker.hivemq.com:8884 wss://test.mosquitto.org:8081`, "worker-src 'self' blob:", "object-src 'none'", "base-uri 'none'"].join('; ');
  document.head.append(csp);
  // In einer fremden Seite eingebettet: nichts anzeigen, nur ein Link zum echten Spiel (frame-ancestors gilt in einer meta-Angabe nicht). Eigene Seiten dürfen.
  let fremd = false; if (top !== self) { try { fremd = top.location.origin !== location.origin; } catch (e) { fremd = true; } }
  if (fremd) {
    const st = document.createElement('style'); st.textContent = 'html{background:#141414!important}body{display:none!important}'; document.head.append(st);
    const a = document.createElement('a'); a.id = 'fleuFremd'; a.href = location.origin + '/'; a.target = '_blank'; a.rel = 'noopener'; a.textContent = 'Fleu herut! öffnen'; a.style.cssText = 'position:fixed;left:0;right:0;top:40%;text-align:center;color:#fff;font:600 18px system-ui,sans-serif'; document.documentElement.append(a); return;
  }

  const gut = v => v === '' || /^\d{1,3}\.\d{1,3}$/.test(v || '');

  // Test-Link auswerten und aus der Adresse nehmen
  const t = Q.get('test');
  if (t != null) { if (t === 'neu') merk('test', ''); else if (t === 'aus') merk('test', null); else if (gut(t) && t) merk('test', t); Q.delete('test'); }
  const ersatz = Q.has('ersatz'); Q.delete('ersatz');
  const rest = (t == null && !ersatz ? location.search : Q.toString() && '?' + Q) + location.hash;   // Einladung (#join=…) und Anmeldung (#access_token=…) wandern mit
  // Auch eine ältere Fassung zeigt oben die normale Adresse. Damit stimmen Links zum Teilen, Anmeldung, Datenschutz und „Neu laden“.
  if (M || t != null || ersatz) { try { history.replaceState(history.state, '', ORT + rest); } catch (e) { /* egal */ } }
  const geh = v => { if (v) location.replace(ORT + 'versionen/' + v + '/' + rest); else { try { history.replaceState(null, '', ORT + rest); } catch (e) { /* egal */ } location.reload(); } };

  if (ersatz) return;   // sw.js: gewählte Fassung gerade nicht erreichbar, diesmal ohne Umschalten starten
  const test = lies('test');
  if (gut(test)) { if (test !== hier) return geh(test); return testHinweis(); }
  const bekannt = lies('fassung');
  if (gut(bekannt) && bekannt !== hier) return geh(bekannt);

  // Allererster Besuch: kurz verdecken, bis die Antwort da ist, damit niemand die falsche Fassung aufblitzen sieht
  let decke = null; const auf = () => { if (decke) decke.remove(); decke = null; };
  if (!gut(bekannt) && !M) { decke = document.createElement('style'); decke.textContent = 'html{background:#141414!important}body{visibility:hidden!important}'; document.head.append(decke); setTimeout(auf, 4000); }
  let beruehrt = false; addEventListener('pointerdown', () => { beruehrt = true; }, { once: true, capture: true });
  (async () => {
    const r = await fetch(SUPA.url + '/rest/v1/rpc/web_fassung', { method: 'POST', headers: { apikey: SUPA.key, 'Content-Type': 'application/json' }, body: '{}' });
    let v = r.status === 404 ? '' : r.ok ? await r.json() : null; if (!gut(v)) return;
    if (v && v !== hier) { const da = await fetch(ORT + 'versionen/' + v + '/', { method: 'HEAD', cache: 'no-store' }); if (da.status === 404) v = ''; else if (!da.ok) return; }   // Notausgang: Fassung fehlt
    merk('fassung', v);
    if (v !== hier && (decke || (!beruehrt && performance.now() < 8000))) { geh(v); return true; }   // sonst beim nächsten Start, nie mitten im Spiel
  })().catch(() => {}).then(weg => { if (!weg) auf(); });

  function testHinweis() {
    addEventListener('DOMContentLoaded', () => {
      const b = document.createElement('button'); b.id = 'fleuTest'; b.textContent = `Testfassung ${String(window.FLEU_VER || '').replace(/^v/, '')}, nur auf diesem Gerät. Beenden`;
      b.style.cssText = 'position:fixed;left:50%;top:calc(8px + env(safe-area-inset-top));transform:translateX(-50%);z-index:99999;max-width:92vw;padding:9px 14px;border:0;border-radius:99px;background:#141414;color:#fff;font:600 13px/1.3 system-ui,sans-serif;box-shadow:0 2px 12px #0006;cursor:pointer';
      b.onclick = () => { merk('test', null); merk('fassung', null); geh(''); }; document.body.append(b); setTimeout(() => b.remove(), 8000);
    });
  }
})();
