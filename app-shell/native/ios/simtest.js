// Automatischer Test im iPhone-Simulator (nur im Test-Build eingebunden, nie in der Store-App).
// Der Mac schreibt Schritte in die Datei simstep.txt im App-Paket („<nr> <aktion> [<wert>]“), das Spiel führt sie aus
// und meldet sich über die Konsole („SIMTEST …“). Fotos macht der Mac selbst nach einer festen Wartezeit.
// Lange Abläufe (Einführung, ganze Partie) laufen im Hintergrund weiter, während der Mac Fotos macht.
(function () {
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const log = (...a) => console.log('SIMTEST', ...a);
  let nerr = 0;
  window.addEventListener('error', e => { nerr++; log('ERR', e.message, (e.filename || '').split('/').pop() + ':' + e.lineno); });
  window.addEventListener('unhandledrejection', e => { nerr++; log('ERR promise', String(e.reason && (e.reason.message || e.reason))); });
  const $ = id => document.getElementById(id);
  const q = s => document.querySelector(s);
  const on = () => [...document.querySelectorAll('.screen.on')].map(e => e.id).join(',') || '-';
  const F = () => window.__fleu;
  const wide = () => {
    const s = document.querySelector('.screen.on'); if (!s) return '';
    const W = innerWidth, bad = [...s.querySelectorAll('*')].filter(e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0 && (r.right > W + 2 || r.left < -2); })
      .filter(e => !e.closest('.lbrow, .chips, .shtabs, .hscroll, [style*="overflow"]')).slice(0, 3).map(e => (e.id || e.className || e.tagName).toString().slice(0, 30));
    return (s.scrollWidth > s.clientWidth + 2 ? ` · ZU BREIT ${s.scrollWidth}>${s.clientWidth}` : '') + (bad.length ? ' · RAGT RAUS ' + bad.join('|') : '');
  };
  const tap = async (el, wait = 600) => { if (!el) return false; el.click(); await sleep(wait); return true; };
  let bg = null;   // laufender Hintergrund-Ablauf

  async function decode(ext) {
    try {
      const r = await fetch('sounds/ui_klick' + ext, { cache: 'no-store' });
      const ab = await r.arrayBuffer();
      if (!ab.byteLength) return 'leer (HTTP ' + r.status + ')';
      const ac = new (window.AudioContext || window.webkitAudioContext)();
      const b = await new Promise((res, rej) => { const p = ac.decodeAudioData(ab, res, rej); if (p && p.then) p.then(res, rej); });
      try { ac.close(); } catch (e) { /* egal */ }
      return 'ok ' + b.duration.toFixed(2) + ' s';
    } catch (e) { return 'FEHLER ' + (e && e.message || e); }
  }
  const humanThrow = () => {
    const G = F().G, t = G.teams[G.turn];
    if (G.phase === 'aim' && t && t.human) { G.phase = 'cpu'; F().cpuThrow(t); return true; }
    return false;
  };
  async function startLobby(btn, len) {
    try { showTitle(); } catch (e) { /* schon im Menü */ }
    await sleep(500); await tap($(btn), 700);
    if (len === 'bens') { await tap($('chMore'), 500); await tap(q("#chLen [data-v='2850']") || q("[data-v='2850']"), 400); }
    else await tap(q(`#chLen [data-v='${len}']`), 300);
    await tap($('lbyGo'), 700);
    if ($('bRand') && $('bRand').offsetParent) await tap($('bRand'), 300);
    if ($('bGo') && $('bGo').offsetParent) await tap($('bGo'), 2500);
    const G = F().G; log('SPIEL gestartet', btn, len, '→', on(), JSON.stringify({ phase: G.phase, hud: !!($('hud') && $('hud').classList.contains('on')) }));
  }
  async function fps(ms) {
    let n = 0; const t0 = performance.now();
    await new Promise(res => { const f = () => { n++; if (performance.now() - t0 < ms) requestAnimationFrame(f); else res(); }; requestAnimationFrame(f); });
    return Math.round(n * 1000 / (performance.now() - t0));
  }

  const A = {
    async info() {
      const p = document.createElement('div');
      p.style.cssText = 'position:fixed;top:0;left:0;visibility:hidden;padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)';
      document.body.appendChild(p); const cs = getComputedStyle(p), C = window.Capacitor || {}, R = getComputedStyle(document.documentElement);
      log('INFO', JSON.stringify({ fenster: innerWidth + 'x' + innerHeight + ' @' + devicePixelRatio, env: [cs.paddingTop, cs.paddingRight, cs.paddingBottom, cs.paddingLeft].join(' '),
        appRand: ['top', 'right', 'bottom', 'left'].map(k => R.getPropertyValue('--safe-area-inset-' + k).trim() || '-').join(' '),
        app: !!(C.isNativePlatform && C.isNativePlatform()), plugins: Object.keys(C.Plugins || {}).join(','), applePlugin: !!(C.isPluginAvailable && C.isPluginAvailable('FleuApple')), version: window.FLEU_VER,
        ogg: new Audio().canPlayType('audio/ogg; codecs="vorbis"'), mp3: new Audio().canPlayType('audio/mpeg'), ua: navigator.userAgent.slice(0, 90) }));
      p.remove();
      for (const id of ['bCpu', 'bOnline', 'bRanked', 'bEM']) {
        const e = $(id); if (!e) continue; const c = getComputedStyle(e);
        log('STIL', id, JSON.stringify({ farbe: c.backgroundColor, verlauf: c.backgroundImage.slice(0, 40) }));
      }
      log('TON entpacken ogg', await decode('.ogg'), '· mp3', await decode('.mp3'));
      log('SEITE start →', on() + wide());
    },
    async sound() {
      try { F().Snd.init(); } catch (e) { log('TON init', String(e)); }
      await sleep(8000); const S = F().Snd.S || {};
      log('TON im Spiel geladen', Object.keys(S).filter(k => S[k]).length + ' von 23', '· Zustand', F().Snd.ctx && F().Snd.ctx.state);
    },
    async home() { bg = null; window.__speed = 1; try { showTitle(); } catch (e) { try { F().goBack(); } catch (e2) { /* weiter */ } } await sleep(500); log('SEITE home →', on()); },
    async click(id) { if (!(await tap($(id)))) { log('FEHLT', id); return; } log('SEITE', id, '→', on() + wide()); },
    async legal(lg) {
      if (!on().includes('scrSettings')) { await A.home(); await tap($('bSettings'), 500); } else if ($('lgBack') && on().includes('scrLegal')) await tap($('lgBack'), 400);
      if (!(await tap(q(`#scrSettings [data-lg='${lg}']`), 700))) { log('FEHLT legal', lg); return; }
      log('SEITE legal', lg, '→', on(), (($('lgBody') || {}).innerText || '').length + ' Zeichen' + wide());
    },
    async shopTab(n) {
      if (!on().includes('scrShop')) { await A.home(); await tap($('bShop'), 900); }
      const b = document.querySelectorAll('#shopTabs button')[+n]; if (!(await tap(b, 700))) { log('FEHLT shopTab', n); return; }
      log('SEITE shop', b.textContent.trim(), '→', on() + wide());
    },
    async best(n) {
      if (!on().includes('scrBest')) { await A.home(); await tap($('bBest'), 2000); }
      const t = q(`#lbTabs [data-t='${n}']`); if (t) await tap(t, 2500);
      log('SEITE best', n, '→', on(), $('lbWeek') ? 'Wochen-Auswahl: ' + $('lbWeek').options.length : '', 'Zeilen: ' + document.querySelectorAll('#lbList .lbr').length + wide());
    },
    async acct(mode) {
      await A.home(); await tap($('acOpen'), 900); const m = q(`[data-cm='${mode}']`); if (m) await tap(m, 500);
      log('SEITE konto', mode, '→', on(), 'Felder: ' + document.querySelectorAll('#scrAcct input').length, 'Google: ' + !!$('ccGoogle') + wide());
    },
    async apple() {
      // Knopf zeigen, auch wenn Apple bei Supabase noch nicht eingeschaltet ist (nur im Test)
      try { window.Cloud.prov.apple = true; } catch (e) { /* egal */ }
      await A.home(); await tap($('acOpen'), 900); const l = q("[data-cm='login']"); if (l) await tap(l, 600);
      await sleep(2500); const b = $('ccApple'), im = b && b.querySelector('img');
      log('APPLE', JSON.stringify({ knopf: !!b, bild: !!im, bildGroesse: im ? im.naturalWidth + 'x' + im.naturalHeight : '-', knopfGroesse: b ? b.offsetWidth + 'x' + b.offsetHeight : '-',
        google: $('ccGoogle') ? $('ccGoogle').offsetWidth + 'x' + $('ccGoogle').offsetHeight : '-', reihenfolge: [...document.querySelectorAll('.ccsso')].map(x => x.id).join(',') }));
    },
    async online() {
      await A.home(); await tap($('bOnline'), 700);
      const n = $('onName'); if (n) { n.value = 'Simulator'; n.dispatchEvent(new Event('input', { bubbles: true })); }
      await tap($('onHost'), 5000);
      log('ONLINE', on(), 'Code:', ($('onCodeBig') && $('onCodeBig').textContent.trim()) || '-', wide());
    },
    tutorial() {
      const me = bg = {};
      (async () => {
        try { showTitle(); } catch (e) { /* egal */ }
        await sleep(400); window.__speed = 6; await tap($('bRules'), 500); await tap($('bTutStart'), 3000);
        let throws = 0, cards = 0, last = '', idle = 0; const t0 = Date.now();
        while (bg === me && Date.now() - t0 < 240000) {
          const G = F().G, c = $('tutCard'), vis = !!(c && c.offsetParent && getComputedStyle(c).visibility !== 'hidden');
          const txt = vis ? ((c.querySelector('.ttitle') || {}).textContent || '') : '';
          if (txt && txt !== last) { cards++; last = txt; }
          const btns = vis ? [...c.querySelectorAll('.tbtn')].filter(x => x.textContent !== 'Beenden') : [];
          const tour = typeof tutTour !== 'undefined' && !!tutTour;
          if (!G.tut && !tour && on().includes('scrTitle') && !btns.length) break;
          const human = G.phase === 'aim' && G.teams[G.turn] && G.teams[G.turn].human;
          if (btns.length) btns[btns.length - 1].click();
          else if (vis && $('tutDo') && !$('tutDo').classList.contains('ok') && human) { try { tutNext(); } catch (e) { /* weiter */ } }
          else if (G.tut && human) { if (++idle > 6) { idle = 0; humanThrow(); throws++; await sleep(1500); } }
          await sleep(250);
        }
        window.__speed = 1;
        log('TUT fertig', JSON.stringify({ karten: cards, wuerfe: throws, sek: Math.round((Date.now() - t0) / 1000), seite: on() }));
      })();
    },
    fullgame() {
      const me = bg = {};
      (async () => {
        await startLobby('bCpu', '500'); window.__speed = 6; const t0 = Date.now(); let n = 0;
        while (bg === me && Date.now() - t0 < 300000) {
          const G = F().G; if (G.phase === 'end') break;
          if (humanThrow()) { n++; await sleep(900); }
          await sleep(250);
        }
        window.__speed = 1; const G = F().G;
        log('SPIEL ende', JSON.stringify({ phase: G.phase, wuerfe: n, sek: Math.round((Date.now() - t0) / 1000), seite: on(), stand: G.teams.map(t => t.throws) }));
      })();
    },
    async bens() { bg = null; window.__speed = 1; await startLobby('bCpu', 'bens'); await sleep(2500); log('LEISTUNG Bensersiel', await fps(5000), 'Bilder/s'); },
    async mess() {   // Woran hängt der Start? Jede Art lädt das Spiel frisch
      const plan = [['leicht', 'ohneart'], ['leicht', 'normal'], ['alt', 'ohneart'], ['alt', 'normal'], ['leicht', 'fein']], i = +(sessionStorage.messI || 0), pl = plan[i], ev = window.__ev;
      if (!pl) { log('MESSENDE'); return; }
      const [name, art] = pl;
      if (sessionStorage.messL !== String(i)) { sessionStorage.messL = i; location.href = '/' + name + '.html?m=' + i; await sleep(20000); return; }
      sessionStorage.messI = i + 1;
      const teil = (t, a) => { for (let k = 0; k < a.length; k += 8) log('MESS', name, art, t, a.slice(k, k + 8).join(' | ')); };
      const t0 = performance.now(), luecken = []; let lt = t0, an = 1;
      const gl = () => { const n = performance.now(); if (n - lt > 300) luecken.push(((lt - t0) / 1000).toFixed(1) + 's:' + Math.round(n - lt)); lt = n; if (an) setTimeout(gl, 30); }; gl();
      const P = CanvasRenderingContext2D.prototype, cp = P.createPattern, seit = () => ((performance.now() - t0) / 1000).toFixed(1) + 's'; let zp = 0;
      P.createPattern = function (q, r) { const t = performance.now(); let e = null, f = ''; try { e = cp.call(this, q, r); } catch (x) { f = x.name; } const d = performance.now() - t; if ((d > 250 || !e) && zp++ < 4) log('MESS', name, art, 'MUSTER', seit(), Math.round(d) + 'ms', e ? 'ok' : 'LEER ' + f, q.width + 'x' + q.height, (new Error().stack || '').split('\n').slice(1, 6).map(x => x.split('@')[0].trim().slice(0, 30)).join('<')); if (f) throw new DOMException('Muster', f); return e; };
      const pc = document.createElement('canvas'); pc.width = pc.height = 2; const pg = pc.getContext('2d'), warte = () => { const t = performance.now(); pg.fillRect(0, 0, 1, 1); pg.getImageData(0, 0, 1, 1); return performance.now() - t; };   // wartet, bis der Malprozess alles abgearbeitet hat
      window.__W = {}; const S = [];
      const huelle = (n, f) => { window.__W[n + 'N'] = f; ev(`__W.${n} = ${n}; ${n} = function (...a) { return __W.${n}N(__W.${n}, this, a); }`); };
      if (art === 'fein') {   // nach je 100 Zeichenbefehlen auf den Malprozess warten: welcher Schwung ist teuer?
        let k = 0, letzte = [], summe = 0; const SUM = {}; window.__sum = SUM;
        for (const m of ['fill', 'stroke', 'fillRect', 'drawImage', 'putImageData', 'fillText', 'strokeRect', 'clip']) { const f = P[m]; P[m] = function (...a) {
          const r = f.apply(this, a); if (this === pg) return r;
          const st = m === 'stroke' ? this.strokeStyle : this.fillStyle; letzte.push(m + ' ' + this.canvas.width + 'x' + this.canvas.height + ' ' + (typeof st === 'string' ? 'farbe' : st && st.constructor.name.slice(6)) + (m === 'stroke' ? ' b' + (this.lineWidth * this.getTransform().a).toFixed(1) + (this.getLineDash().length ? ' strichel' : '') : '') + (this.shadowBlur ? ' blur' + this.shadowBlur : '') + (this.globalCompositeOperation === 'source-over' ? '' : ' ' + this.globalCompositeOperation) + (this.filter && this.filter !== 'none' ? ' ' + this.filter : ''));
          if (++k % 100 === 0) { const d = warte(); summe += d; const ort = (new Error().stack || '').split('\n').slice(1, 9).map(x => x.split('@')[0].trim().slice(0, 20)).filter(x => x && x !== 'mk').slice(0, 4).join('<'), z = SUM[ort] || (SUM[ort] = [0, 0]); z[0] += d; z[1]++; if (d > 150 && S.length < 15) { const H = {}; for (const q of letzte) H[q] = (H[q] || 0) + 1; S.push(`${seit()} nr${k} ${Math.round(d)}ms [${Object.entries(H).sort((x, y) => y[1] - x[1]).slice(0, 4).map(q => q[1] + '× ' + q[0]).join('; ')}] in ${(new Error().stack || '').split('\n').slice(1, 7).map(x => x.split('@')[0].trim().slice(0, 20)).join('<')}`); } letzte = []; }
          return r; }; }
        window.__fein = () => `${k} Befehle, gewartet ${Math.round(summe)} ms`;
      }
      if (art === 'ohnestrichel') P.setLineDash = function () { };
      if (art === 'ohnekahl') ev("laubZeit = () => 'herbst'; artKey = ''");
      if (art === 'ohneart') { let erg = null; huelle('makePatterns', (f, me, a) => { const v = warte(), t = performance.now(); f.apply(me, a); const js = performance.now() - t; log('MESS', name, art, 'makePatterns davor', Math.round(v), 'js', Math.round(js), 'malen', Math.round(warte()), 'noch einmal', Math.round(warte())); }); }
      log('MESS', name, art, 'START', location.pathname);
      await startLobby('bCpu', 'bens'); await sleep(8000); if (art === 'fein') { for (const x of S) log('MESS', name, art, x); log('MESS', name, art, 'SUMME', window.__fein()); teil('TEUERSTE', Object.entries(window.__sum).sort((a, b) => b[1][0] - a[1][0]).slice(0, 24).map(([n, r]) => `${n} ${Math.round(r[0])}ms/${r[1] * 100}`)); }
      const G = F().G; const gz = async ms => { const n = G.fpsN, r = await fps(ms); return ((G.fpsN - n) / ms * 1000).toFixed(0) + '/' + r; };
      log('MESS', name, art, 'BILDER', await gz(4000), await gz(4000)); log('MESS', name, art, 'LUECKEN', luecken.join(' ') || 'keine'); an = 0;
      location.href = '/leicht.html?w=' + i; await sleep(20000);
    },
    async two() {
      bg = null; window.__speed = 1; await startLobby('bTwo', '500');
      if (on().includes('scrSelect')) { await tap($('bRand'), 300); await tap($('bGo'), 2500); }
      const G = F().G; log('SPIEL zu zweit', on(), JSON.stringify({ phase: G.phase, teams: G.teams.map(t => !!t.human) }));
    },
    async throw1() { if (humanThrow()) log('WURF'); else log('WURF nicht dran', F().G.phase); },
    async pause() { try { F().goBack(); } catch (e) { /* egal */ } await sleep(700); log('SEITE pause →', on()); },
    async quit() { await tap($('bQuit'), 1200); log('SEITE quit →', on()); },
    async share() { await A.home(); await tap($('bShareApp'), 1500); log('TEILEN geöffnet'); },
    async google() {
      await A.home(); await tap($('acOpen'), 900); const l = q("[data-cm='login']"); if (l) await tap(l, 400);
      if ($('ccGoogle')) { $('ccGoogle').click(); log('GOOGLE geöffnet'); } else log('GOOGLE kein Knopf');
    },
    async noop() { /* nur warten */ },
    async done() { log('FERTIG', JSON.stringify({ fehler: nerr, seite: on() })); }
  };
  let last = '';
  async function poll() {
    try {
      const r = await fetch('simstep.txt?' + Date.now(), { cache: 'no-store' });
      const t = (await r.text()).trim();
      if (t && t !== last && /^\d+ /.test(t)) {
        last = t; const parts = t.split(' '); const id = parts[0], act = parts[1], arg = parts.slice(2).join(' ');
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
