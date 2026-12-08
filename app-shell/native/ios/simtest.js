// Automatischer Rundgang im iPhone-Simulator (nur im Test-Build eingebunden, nie in der Store-App).
// Meldet sich über die Konsole: „SIMTEST SHOT nn-name“ = jetzt Bildschirmfoto, „SIMTEST DO deeplink“ = Deep-Link senden.
(function () {
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const log = (...a) => console.log('SIMTEST', ...a);
  let nerr = 0, n = 0;
  window.addEventListener('error', e => { nerr++; log('ERR', e.message, (e.filename || '').split('/').pop() + ':' + e.lineno); });
  window.addEventListener('unhandledrejection', e => { nerr++; log('ERR promise', String(e.reason && (e.reason.message || e.reason))); });
  const $ = id => document.getElementById(id);
  const on = () => [...document.querySelectorAll('.screen.on')].map(e => e.id).join(',') || '-';
  const shot = async (name, before = 1200) => { await sleep(before); n++; log('SHOT ' + String(n).padStart(2, '0') + '-' + name); await sleep(1600); };
  const click = async (id, wait = 800) => { const el = $(id); if (!el) { log('FEHLT', id); return false; } el.click(); await sleep(wait); return true; };
  const home = async () => { for (let i = 0; i < 4 && !on().includes('scrTitle'); i++) { try { window.__fleu.goBack(); } catch (e) { /* weiter */ } await sleep(600); } };
  const wide = () => { const s = document.querySelector('.screen.on'); return s && s.scrollWidth > s.clientWidth + 2 ? ` · ZU BREIT ${s.scrollWidth}>${s.clientWidth}` : ''; };
  async function decode(ext) {
    try {
      const r = await fetch('sounds/ui_klick' + ext); if (!r.ok) return 'HTTP ' + r.status;
      const ab = await r.arrayBuffer(), ac = new (window.AudioContext || window.webkitAudioContext)();
      const b = await new Promise((res, rej) => { const p = ac.decodeAudioData(ab, res, rej); if (p && p.then) p.then(res, rej); });
      try { ac.close(); } catch (e) { /* egal */ }
      return 'ok ' + b.duration.toFixed(2) + ' s';
    } catch (e) { return 'FEHLER ' + (e && e.message || e); }
  }
  async function run() {
    await sleep(4500);
    const p = document.createElement('div');
    p.style.cssText = 'position:fixed;top:0;left:0;visibility:hidden;padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)';
    document.body.appendChild(p); const cs = getComputedStyle(p);
    const C = window.Capacitor || {};
    log('INFO', JSON.stringify({
      fenster: innerWidth + 'x' + innerHeight + ' @' + devicePixelRatio, rand: [cs.paddingTop, cs.paddingRight, cs.paddingBottom, cs.paddingLeft].join(' '),
      app: !!(C.isNativePlatform && C.isNativePlatform()), plattform: C.getPlatform && C.getPlatform(), plugins: Object.keys(C.Plugins || {}).join(','),
      ogg: new Audio().canPlayType('audio/ogg; codecs="vorbis"'), mp3: new Audio().canPlayType('audio/mpeg'), version: window.FLEU_VER, ua: navigator.userAgent
    }));
    p.remove();
    log('TON ogg', await decode('.ogg'), '· mp3', await decode('.mp3'));
    try { Snd.init(); } catch (e) { log('TON init', String(e)); }
    await shot('hauptmenue', 300);
    const pages = [['bSettings', 'einstellungen'], ['bRules', 'regeln'], ['bShop', 'shop'], ['bBest', 'bestenliste'], ['bEM', 'einzelmeisterschaft'],
      ['bRanked', 'wettkampf'], ['bOnline', 'gegen-freunde'], ['bClubs', 'verein'], ['bFeedback', 'feedback']];
    for (const [b, name] of pages) {
      if (await click(b)) { log('SEITE', b, '→', on() + wide()); await shot(name, 700); await home(); }
    }
    try { const S = Snd.S || {}; log('TON geladen', Object.keys(S).filter(k => S[k]).length + ' von 23', '· Zustand', Snd.ctx && Snd.ctx.state); } catch (e) { log('TON', String(e)); }
    // Konto, Google-Anmeldung, Rückweg per Deep-Link
    await click('acBar', 1200); log('SEITE acBar →', on() + wide()); await shot('konto', 600);
    if ($('ccGoogle')) {
      $('ccGoogle').click(); await sleep(5000); await shot('google-anmeldung', 300);
      log('DO deeplink'); await sleep(5000); await shot('nach-deeplink', 300);
    } else log('INFO kein Google-Knopf (Server-Einstellung oder offline)');
    await home();
    // Partie gegen den Computer
    await click('bCpu'); log('SEITE bCpu →', on() + wide()); await shot('lobby', 500);
    await click('lbyGo', 4000); log('SPIEL', on()); await shot('spiel-zielen', 1500);
    for (let i = 0; i < 5; i++) {
      const G = window.__fleu && window.__fleu.G;
      if (G && G.phase === 'aim' && G.teams[G.turn] && G.teams[G.turn].human) { G.phase = 'cpu'; window.__fleu.cpuThrow(G.teams[G.turn]); }
      await sleep(5500);
    }
    await shot('spiel-nach-wuerfen', 300);
    log('FERTIG', JSON.stringify({ fehler: nerr, bilder: n }));
  }
  if (document.readyState === 'complete') run(); else addEventListener('load', run);
})();
