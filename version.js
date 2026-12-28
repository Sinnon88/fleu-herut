/* Fleu herut! – welche Fassung im Browser läuft (Admin-Menü, Seite „App-Version“).
   Die neueste Fassung liegt immer in index.html, ältere in versionen/NUMMER/. Der Server sagt mit web_fassung(), welche live ist: '' = immer die neueste.
   Läuft nur im Browser, nie in den Apps. Ohne Antwort vom Server bleibt es bei der zuletzt bekannten Fassung, sonst startet die neueste.
   Nur auf diesem Gerät testen: ?test=neu, ?test=18.41, beenden mit ?test=aus. */
(function () {
  const M = /^(.*\/)versionen\/(\d{1,3}\.\d{1,3})\/(index\.html)?$/.exec(location.pathname), ORT = M ? M[1] : location.pathname.replace(/[^/]*$/, ''), hier = M ? M[2] : '';
  const Q = new URLSearchParams(location.search), lokal = /^(localhost|127\.0\.0\.1)$/.test(location.hostname), S = lokal && Q.get('supa');
  const SUPA = { url: S && /^https?:\/\/[\w.:-]+$/.test(S) ? S : 'https://viumdieisapdmcgwribj.supabase.co', key: 'sb_publishable_WiUbYTXuzmnWjtt9E2VbTA_JeA2DInb' };
  const lies = k => { try { return localStorage.getItem('fleu_' + k); } catch (e) { return null; } }, merk = (k, v) => { try { if (v == null) localStorage.removeItem('fleu_' + k); else localStorage.setItem('fleu_' + k, v); } catch (e) { /* gesperrt: geht auch ohne */ } };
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
