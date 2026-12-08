// Automatischer Test im iPhone-Simulator (nur im Test-Build eingebunden, nie in der Store-App).
// Der Mac schreibt Schritte in die Datei simstep.txt im App-Paket („<nr> <aktion> [<wert>]“), das Spiel führt sie aus
// und meldet sich über die Konsole („SIMTEST …“). Fotos macht der Mac selbst nach einer festen Wartezeit.
(function () {
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const log = (...a) => console.log('SIMTEST', ...a);
  let nerr = 0;
  window.addEventListener('error', e => { nerr++; log('ERR', e.message, (e.filename || '').split('/').pop() + ':' + e.lineno); });
  window.addEventListener('unhandledrejection', e => { nerr++; log('ERR promise', String(e.reason && (e.reason.message || e.reason))); });
  const $ = id => document.getElementById(id);
  const on = () => [...document.querySelectorAll('.screen.on')].map(e => e.id).join(',') || '-';
  const wide = () => { const s = document.querySelector('.screen.on'); return s && s.scrollWidth > s.clientWidth + 2 ? ` · ZU BREIT ${s.scrollWidth}>${s.clientWidth}` : ''; };
  const P = () => (window.Capacitor && window.Capacitor.Plugins) || {};
  async function decode(ext) {
    try {
      const r = await fetch('sounds/ui_klick' + ext, { cache: 'no-store' });
      const ab = await r.arrayBuffer();
      if (!ab.byteLength) return 'leer (HTTP ' + r.status + ')';
      const ac = new (window.AudioContext || window.webkitAudioContext)();
      const b = await new Promise((res, rej) => { const p = ac.decodeAudioData(ab, res, rej); if (p && p.then) p.then(res, rej); });
      try { ac.close(); } catch (e) { /* egal */ }
      return 'ok ' + b.duration.toFixed(2) + ' s (HTTP ' + r.status + ', ' + ab.byteLength + ' B)';
    } catch (e) { return 'FEHLER ' + (e && e.message || e); }
  }
  const A = {
    async info() {
      const p = document.createElement('div');
      p.style.cssText = 'position:fixed;top:0;left:0;visibility:hidden;padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)';
      document.body.appendChild(p); const cs = getComputedStyle(p); const C = window.Capacitor || {};
      log('INFO', JSON.stringify({ fenster: innerWidth + 'x' + innerHeight + ' @' + devicePixelRatio, rand: [cs.paddingTop, cs.paddingRight, cs.paddingBottom, cs.paddingLeft].join(' '),
        app: !!(C.isNativePlatform && C.isNativePlatform()), plugins: Object.keys(C.Plugins || {}).join(','),
        ogg: new Audio().canPlayType('audio/ogg; codecs="vorbis"'), mp3: new Audio().canPlayType('audio/mpeg'), version: window.FLEU_VER,
        cssVars: ['top', 'right', 'bottom', 'left'].map(k => getComputedStyle(document.documentElement).getPropertyValue('--safe-area-inset-' + k).trim() || '-').join(' '),
        systemBars: Object.keys((C.Plugins || {}).SystemBars || {}).join(','), screen: screen.width + 'x' + screen.height }));
      p.remove();
      for (const id of ['bCpu', 'bOnline', 'bRanked', 'bEM']) {
        const e = $(id); if (!e) continue; const c = getComputedStyle(e);
        log('STIL', id, JSON.stringify({ img: c.backgroundImage.slice(0, 60), farbe: c.backgroundColor, ap: c.appearance || c.webkitAppearance, op: c.opacity, dis: e.disabled, cls: e.className }));
      }
      log('TON ogg', await decode('.ogg'), '· mp3', await decode('.mp3'));
    },
    async home() { for (let i = 0; i < 4 && !on().includes('scrTitle'); i++) { try { window.__fleu.goBack(); } catch (e) { /* weiter */ } await sleep(500); } log('SEITE home →', on()); },
    async click(id) { const el = $(id); if (!el) { log('FEHLT', id); return; } el.click(); await sleep(600); log('SEITE', id, '→', on() + wide()); },
    async game() {
      await A.click('bCpu'); await sleep(400); await A.click('lbyGo'); await sleep(500);
      if ($('bRand')) { $('bRand').click(); await sleep(200); }
      if ($('bGo')) { $('bGo').click(); await sleep(1500); }
      log('SPIEL', on(), JSON.stringify({ phase: window.__fleu.G.phase, hud: !!($('hud') && $('hud').classList.contains('on')) }));
    },
    async throws(n) {
      for (let i = 0; i < (+n || 3); i++) {
        const F = window.__fleu, G = F.G, t = G.teams[G.turn];
        if (G.phase === 'aim' && t && t.human) { G.phase = 'cpu'; F.cpuThrow(t); }
        await sleep(4500);
      }
      const G = window.__fleu.G; log('SPIEL', G.phase, JSON.stringify(G.teams.map(t => t.throws)));
    },
    async sound() {
      const F = window.__fleu; if (!F || !F.Snd) { log('TON kein Zugriff'); return; }
      try { F.Snd.init(); } catch (e) { log('TON init', String(e)); }
      await sleep(9000); const S = F.Snd.S || {};
      log('TON im Spiel geladen', Object.keys(S).filter(k => S[k]).length + ' von 23', '· Zustand', F.Snd.ctx && F.Snd.ctx.state);
    },
    async google() { await A.click('acBar'); await sleep(600); if ($('ccGoogle')) { $('ccGoogle').click(); log('GOOGLE geöffnet'); } else log('GOOGLE kein Knopf'); },
    async closeBrowser() { try { await P().Browser.close(); log('BROWSER zu'); } catch (e) { log('BROWSER', String(e)); } },
    async done() { log('FERTIG', JSON.stringify({ fehler: nerr })); }
  };
  let last = '';
  async function poll() {
    try {
      const r = await fetch('simstep.txt?' + Date.now(), { cache: 'no-store' });
      const t = (await r.text()).trim();
      if (t && t !== last && /^\d+ /.test(t)) {
        last = t; const [id, act, arg] = t.split(' ');
        log('STEP', t);
        if (A[act]) { try { await A[act](arg); } catch (e) { log('ERR schritt', act, String(e)); } } else log('FEHLT aktion', act);
        log('DONE', id);
      }
    } catch (e) { /* Datei noch nicht da */ }
    setTimeout(poll, 300);
  }
  const start = () => { log('READY'); poll(); };
  if (document.readyState === 'complete') setTimeout(start, 500); else addEventListener('load', () => setTimeout(start, 500));
})();
