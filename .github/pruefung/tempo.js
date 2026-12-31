// Tempo-Vergleich: spielt die neue Fassung gegen die alte und wird rot, wenn die neue langsamer ist.
//   node tempo.js ALT NEU [szene,szene] [paare] [bremse]      ALT/NEU: „18.43“ (aus versionen/) oder Pfad zu einem Ordner mit index.html
// Szenen: wurf (gegen den Computer, Finger zielt und zoomt), haupt (dasselbe am Markt und am Leuchtturm), online (Partie zu zweit), dauer (10 Minuten am Stück),
//   auto (langsames Handy mit eingeschalteter Schärfe-Automatik: die Automatik darf selbst keine Aussetzer machen),
//   weit (Qualität hoch, vor jedem Wurf nah, beim Rollen in 0,6 s ganz herausgezoomt, auch beim Computer: zählt, wie oft Bodenkacheln neu gemalt werden),
//   netz (nur die neue Fassung: Die Verbindung reißt still ab, die Partie muss von selbst weitergehen).
// Gemessen wird an einem gebremsten, nachgestellten Handy, abwechselnd alt/neu/neu/alt, damit Schwankungen des Rechners beide gleich treffen.
// Der Server des Spiels ist gesperrt, es entstehen keine echten Daten. Ergebnis: out/tempo/SZENE.json und .md
const { chromium } = require('playwright'), fs = require('fs'), path = require('path'), http = require('http');
const [, , ALT, NEU = '.', SZENEN = 'wurf,haupt,online', PAARE = '3', BREMSE = '3'] = process.argv;
const REPO = path.join(__dirname, '../..'), OUT = process.env.OUT || path.join(REPO, 'out/tempo'), schlaf = ms => new Promise(r => setTimeout(r, ms));
const SEK = +process.env.SEK || 60, DAUER = +process.env.DAUER || 600, DICHTE = +process.env.DICHTE || 0, ZUGLEICH = process.env.ZUGLEICH ? +process.env.ZUGLEICH : require('os').cpus().length >= 4;
// Ein Fehler, den die Messung finden MUSS (Selbsttest der Prüfung, siehe tempo-probe.js): wird nur in die neue Fassung gesetzt
const STOER = process.env.STOER || '';
const bremseIn = szene => szene === 'auto' ? +BREMSE * 2 : szene === 'weit' ? Math.max(4, +BREMSE) : +BREMSE;   // weit: erst ab vierfach gebremst reicht die Zeit je Bild nicht mehr für das Land, das war der Fehler von 18.43

const ART = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.webp': 'image/webp', '.png': 'image/png', '.ogg': 'audio/ogg', '.mp3': 'audio/mpeg', '.webmanifest': 'application/json' };
function seite(was, neu) {   // liefert eine Fassung unter eigener Adresse aus, wie in der App (ohne version.js)
  const alt = /^\d+\.\d+$/.test(was), wurzel = alt ? REPO : path.resolve(was), index = alt ? path.join(REPO, 'versionen', was, 'index.html') : path.join(wurzel, 'index.html');
  let s = fs.readFileSync(index, 'utf8'); const H = 'window.__draw = draw;'; if (s.split(H).length !== 2) throw new Error('Einbaustelle fehlt: ' + index);
  s = s.replace(/<script src="[./]*version\.js"><\/script>/, '').replace(H, H + '\nwindow.__ev = s => eval(s);\n' + (neu ? STOER : ''));
  const srv = http.createServer((q, r) => {
    const n = path.normalize(decodeURIComponent(q.url.split('?')[0])); if (n === '/') { r.writeHead(200, { 'content-type': ART['.html'] }); return r.end(s); }
    const f = path.join(wurzel, n); if (!f.startsWith(wurzel + path.sep) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'content-type': ART[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  return new Promise(z => srv.listen(0, '127.0.0.1', () => z({ url: `http://localhost:${srv.address().port}/`, name: (s.match(/FLEU_VER = "v([\d.]+)"/) || [])[1], zu: () => srv.close() })));
}

// ---- läuft in der Seite, vor dem Spiel
function vorher(saat) {
  let z = saat; Math.random = () => { z = (z * 16807) % 2147483647; return z / 2147483647; };
  window.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'android', Plugins: {}, isPluginAvailable: () => false };
  const M = window.__M = { an: false, L: [], n: {}, arbeit: 0, bef: 0, pkt: 0, kach: 0, leer: false, lang: [], fehler: [] }, zahl = k => { if (M.an) M.n[k] = (M.n[k] || 0) + 1; };
  addEventListener('error', e => { if (e.message) M.fehler.push(e.message); }); addEventListener('unhandledrejection', e => M.fehler.push('Promise ' + (e.reason && e.reason.message || e.reason)));
  const er = console.error; console.error = (...a) => { const t = a.map(x => x && x.message || String(x)).join(' '); if (!/Failed to fetch|Failed to load|ERR_/.test(t)) M.fehler.push(t); er.apply(console, a); };   // das Spiel fängt Zeichenfehler selbst ab und meldet sie nur hier
  try { new PerformanceObserver(l => l.getEntries().forEach(e => { if (M.an) M.lang.push(Math.round(e.duration)); })).observe({ type: 'longtask' }); } catch (e) { /* kennt der Browser nicht */ }
  const raf = window.requestAnimationFrame.bind(window); window.requestAnimationFrame = f => raf(t => { const a = performance.now(); try { f(t); } finally { M.arbeit += performance.now() - a; } });
  // Zeichenbefehle zählen: hängt nicht vom Rechner ab und zeigt, ob je Bild mehr gemalt wird als vorher
  const P = CanvasRenderingContext2D.prototype, MALT = new Set(['fill', 'stroke', 'drawImage', 'fillRect', 'fillText', 'clip']);   // M.leer (nur Szene weit): zählen, aber nicht ausführen
  for (const k of ['fill', 'stroke', 'drawImage', 'fillRect', 'fillText', 'clip', 'createPattern', 'getImageData', 'createRadialGradient', 'createLinearGradient', 'putImageData']) { const o = P[k]; P[k] = function (...a) { zahl(k); M.bef++; if (M.an && (k === 'drawImage' || k === 'fillRect') && this.canvas.id === 'world') { const T = this.getTransform(), w = k === 'fillRect' ? a[2] : a.length > 5 ? a[7] : a.length > 3 ? a[3] : a[0].width, h = k === 'fillRect' ? a[3] : a.length > 5 ? a[8] : a.length > 3 ? a[4] : a[0].height; M.pkt += Math.min(this.canvas.width * this.canvas.height, Math.abs(w * h * (T.a * T.d - T.b * T.c)) || 0); } if (M.leer && MALT.has(k)) return; return o.apply(this, a); }; }
  const ce = document.createElement.bind(document); document.createElement = (n, o) => { if (String(n).toLowerCase() === 'canvas') zahl('leinwand'); return ce(n, o); };
  const si = Storage.prototype.setItem; Storage.prototype.setItem = function (k, v) { zahl('merken'); if (M.an) M.n.menge = (M.n.menge || 0) + String(v).length; return si.call(this, k, v); };
  const fe = window.fetch; window.fetch = (...a) => { if (/supabase/.test(String((a[0] && a[0].url) || a[0]))) zahl('abfragen'); return fe(...a); };   // nur Server-Abfragen: Töne lädt das Spiel auch mit fetch, je nach Rechner mal vor, mal nach dem Start der Messung
}
// ---- läuft in der Seite, sobald das Spiel da ist: je gezeichnetem Bild Phase, Abstand, Arbeitszeit
function messer() {
  const M = window.__M, G = window.__fleu.G; let f0 = G.fpsN || 0, vor = 0, wurf = null, t1 = 0;
  const raf = Object.getPrototypeOf(window).requestAnimationFrame || window.requestAnimationFrame;
  const takt = () => { raf.call(window, takt); const n = performance.now(), A = G.throwAnim; if (A !== wurf) { wurf = A; if (A) { t1 = n; if (M.an) M.n.alle = (M.n.alle || 0) + 1; } }
    if ((G.fpsN || 0) === f0) return; f0 = G.fpsN; M.letzt = n; const d = n - vor; vor = n; const w = M.arbeit, c = M.bef, u = M.pkt, b = M.kach; M.arbeit = M.bef = M.pkt = M.kach = 0; if (!M.an) return;
    const ph = A ? (n - t1 < 800 ? 'abwurf' : 'rollen') : G.phase === 'aim' ? (window.__finger ? 'zielen' : 'ruhe') : 'sonst'; M.L.push([ph, d, w, n, c, u, b]); };
  raf.call(window, takt);
}
const START = o => `(() => { AutoQ.off = ${!o.auto}; Object.assign(G, { datum: 1228, mode: 'cpu', weather: '${o.wetter}', time: 11, wind: 'maessig', leg: 1500, zielM: 150, diff: 1, help: 1 });
  const rs = randomSquad([]), X = a => a.map(i => WERFER[i]), T = { start: X(rs.start), bank: X(rs.bank), club: cpuClub(), weiser: [bwObj(BW_BUILTIN[0])] };
  const neu = s => { newTeams(T, Object.assign({}, T, { club: cpuClub() })); startMatch(s); ${o.haupt ? `if (typeof streckeJetzt === 'function') streckeJetzt();` : ''} };   // Seit 18.44 entsteht die Strecke in Stücken: Wer Gebäude sucht, baut sie sofort zu Ende
  ${o.haupt ? `for (const h of HAUPT) { h.aus = false; h.teile = null; hsLaden(h); } let s = ${o.saat}; neu(s); while (!(G.course.mk && G.course.lt) && s < ${o.saat} + 12) neu(++s);
  const c = G.course, wo = c.${o.haupt}; if (!wo) throw new Error('Gebäude fehlt: ${o.haupt}'); G.teams.forEach(t => { Object.assign(t.ball, PH.place(c, wo.s - 70, 0)); t.hist = t.hist.map(() => uOf(t)); }); resetAim();` : `neu(${o.saat});`} G.paused = false; })()`;
// Szene weit: zoomt jeden Wurf gleich, auch den des Computers: vorher 1,5, ab 0,8 s nach dem Abwurf (da beginnt „rollen“) in 0,6 s auf 0,5 und dort bleiben.
// Bodenkacheln werden an der Funktion gezählt, die sie malt: Die Leinwände werden wiederverwendet, an ihnen sieht man es nicht. bodenKachel gibt es seit 18.42
// Gemalt wird hier nichts (M.leer): In voller Schärfe schafft der Rechner ohne Grafikchip nur 10 Bilder/s und zeigt den Fehler kaum. So bleibt die gebremste Rechenzeit des Spiels übrig, wie auf dem Handy
// Weil nichts gemalt wird, hielte das Spiel seine Bilder für verloren (gfxLeer) und baute bei jedem Zug alles neu auf. Deshalb ist diese Prüfung hier aus
const WEIT = `(() => { __M.leer = true; gfxLeer = () => false; G.set.qual = 'hoch'; resize(); const M = window.__M, male = bodenKachel; bodenKachel = function (...a) { M.kach++; return male.apply(this, a); };
  if (typeof malerPost === 'function') { const post = malerPost; malerPost = m => { if (m.t === 'boden') M.maler = (M.maler || 0) + 1; return post(m); }; }   // seit 18.44 malt der zweite Rechenkern: Die Szene gilt, wenn dort welche entstehen. Gezählt wird nur, was das Spiel selbst malt
  let wurf = null, t0 = 0;
  const takt = () => { requestAnimationFrame(takt); const n = performance.now(), A = G.throwAnim; if (A !== wurf) { wurf = A; t0 = n; }
    const z = A ? 1.5 * Math.pow(1 / 3, clamp((n - t0 - 800) / 600, 0, 1)) : 1.5; if (Math.abs(G.zoom - z) > 1e-6) { G.lastInput = n; setZoom(z); } }; takt(); })()`;

async function handy(b, S, o) {
  const cx = await b.newContext({ viewport: { width: 360, height: 780 }, deviceScaleFactor: DICHTE || o.dichte || 1, isMobile: true, hasTouch: true, serviceWorkers: 'block', locale: 'de-DE' }), p = await cx.newPage();
  p.post = { aim: 0, wurf: 0, grund: 0 }; await p.addInitScript(vorher, o.saat);
  await p.route(u => u.hostname !== 'localhost', r => r.abort());
  if (o.draht) await p.routeWebSocket(/realtime/, w => { const L = o.draht; L.add(w); w.onClose(() => L.delete(w)); w.onMessage(t => { if (w.tot) return; let m; try { m = JSON.parse(t); } catch (e) { return; } const art = m.event === 'broadcast' && m.payload && m.payload.payload ? m.payload.payload.t : 'takt'; p.post[art === 'aim' ? 'aim' : ['throw', 'state', 'start', 'sub', 'skip'].includes(art) ? 'wurf' : 'grund']++;
    if (m.event === 'broadcast') { const s = JSON.stringify({ topic: m.topic, event: 'broadcast', payload: m.payload, ref: null }); for (const x of L) if (x !== w && !x.tot) x.send(s); } else w.send(JSON.stringify({ topic: m.topic, event: 'phx_reply', payload: { status: 'ok', response: {} }, ref: m.ref })); }); });
  await p.goto(S.url); await p.waitForFunction(() => window.__ev && window.__fleu, null, { timeout: 60000 }); await schlaf(1500); await p.evaluate(messer);
  const cdp = await cx.newCDPSession(p); await cdp.send('Performance.enable'); return { p, cdp, cx, ev: s => p.evaluate(s => window.__ev(s), s) };
}
const kennzahl = async h => { const m = Object.fromEntries((await h.cdp.send('Performance.getMetrics')).metrics.map(x => [x.name, x.value])); return m; };
// Ein Finger zielt in kleinen Schritten wie ein Mensch, jeder zweite Wurf vorher mit zwei Fingern gezoomt, dann „Werfen“
async function fingerWurf(h, n, ohneZoom) {
  const T = (type, pts) => h.cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts.map(([x, y], id) => ({ x, y, id })) });
  await h.p.evaluate(() => { window.__finger = true; });
  if (n % 2 && !ohneZoom) { const r = n % 4 === 1 ? 1 : -1; await T('touchStart', [[180, 260]]); await T('touchStart', [[180, 260], [180, 380]]); for (let i = 1; i <= 12; i++) { await T('touchMove', [[180, 260 - r * i * 3], [180, 380 + r * i * 3]]); await schlaf(16); } await T('touchEnd', []); await schlaf(200); await h.ev(`setZoom(${r > 0 ? 4.16 : 1.66})`); }   // danach gleicher Zoom in beiden Fassungen: Liegt die Sprechblase unter den Fingern, zoomt 18.43 gar nicht, und näher dran füllt alles mehr Bildpunkte
  const z = [-14, 10, 4, -8, 16][n % 5]; // freie Stelle suchen: Auf der Sprechblase des Bahnweisers nimmt das Feld keinen Finger an
  const frei = await h.p.evaluate(() => [[180, 300], [180, 400], [110, 340], [250, 340], [180, 460], [110, 220], [250, 220], [180, 200]].filter(([x, y]) => { const e = document.elementFromPoint(x, y); return e && e.id === 'world'; }));
  let X = 180, Y = 300; for (const [x, y] of frei) { X = x; Y = y; await T('touchStart', [[X, Y]]); if (await h.ev('!!drag')) break; await T('touchEnd', []); await schlaf(150); }   // Blase kann dazwischen aufgehen. Nimmt keine Stelle den Finger an, zählt der Versuch als „ohne Wirkung“
  if (!frei.length) await T('touchStart', [[X, Y]]);
  for (let i = 1; i <= 45; i++) { await T('touchMove', [[X + z * Math.sin(i / 9), Y + Math.min(100, i * 4)]]); await schlaf(16); }
  await T('touchEnd', []); let gut = false; for (let i = 0; i < 15 && !gut; i++) { await schlaf(100); gut = await h.ev('!!(G.aim && G.aim.set)'); } await h.p.evaluate(() => { window.__finger = false; });
  if (gut) await h.ev('throwNow()'); return gut;
}

async function lauf(szene, S, GEGNER, saat) {
  const b = await chromium.launch({ args: ['--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows'] }), draht = ['online', 'netz'].includes(szene) ? new Set() : null;
  let g = null, gb = null;
  try {
    const h = await handy(b, S, { saat, draht, dichte: szene === 'weit' ? 2 : 1 }), sek = szene === 'dauer' ? DAUER : szene === 'netz' ? 150 : SEK;
    if (draht) {   // Gegner: immer die alte Fassung, ungebremst, in einem eigenen Browser
      gb = await chromium.launch(); g = await handy(gb, GEGNER, { saat: saat + 1, draht }); await h.ev(`AutoQ.off = true; { const o = Net.send; Net.send = function (m) { if (m.t === 'start') m.seed = ${saat}; return o.call(this, m); }; } openOnline(); G.leg = 1500; G.weather = 'wolken'; Net.host()`);
      await h.p.waitForFunction(() => /^[A-Z]{4}\d$/.test(document.getElementById('onCodeBig').textContent), null, { timeout: 15000 }); const code = await h.p.textContent('#onCodeBig');
      await g.ev(`openOnline(); Net.join("${code}")`); for (const x of [h, g]) await x.p.waitForFunction(() => { const e = document.querySelector('.screen.on'); return e && e.id === 'scrSelect'; }, null, { timeout: 25000 });
      for (const x of [h, g]) { await x.p.evaluate(() => document.getElementById('bRand').click()); await schlaf(400); await x.p.evaluate(() => document.getElementById('bGo').click()); }
      for (const x of [h, g]) await x.p.waitForFunction(() => window.__ev('Net.live'), null, { timeout: 25000 });
    } else await h.ev(START({ wetter: ['haupt', 'weit'].includes(szene) ? 'sonne' : 'wolken', saat: szene === 'haupt' ? 27 : 12, haupt: szene === 'haupt' && (saat % 2 ? 'lt' : 'mk'), auto: szene === 'auto' }));
    if (szene === 'weit') await h.ev(WEIT);
    await schlaf(2500); const bremse = bremseIn(szene); if (bremse > 1) await h.cdp.send('Emulation.setCPUThrottlingRate', { rate: bremse });
    await h.cdp.send('HeapProfiler.collectGarbage'); const k0 = await kennzahl(h); await h.p.evaluate(() => { const M = window.__M; M.L.length = 0; M.n = {}; M.arbeit = M.kach = 0; M.an = true; });
    const t0 = Date.now(), post0 = { ...h.p.post }; let riss = 0, vorRiss = 0, n = 0, leer = 0, seit = 0, taub = 0;
    while (Date.now() - t0 < sek * 1000) {
      if (szene === 'netz') { const w = await h.ev('G.teams[0].throws + G.teams[1].throws');   // Leitung bleibt scheinbar offen, es kommt nur nichts mehr an, wie beim Wechsel von WLAN zu Mobilfunk
        if (!riss && w >= 2) { riss = Date.now(); vorRiss = w; for (const x of [...draht]) { x.tot = true; draht.delete(x); } } else if (riss && w >= vorRiss + 3 && w === await g.ev('G.teams[0].throws + G.teams[1].throws')) return { weiter: (Date.now() - riss) / 1000 }; }
      if (g && await g.ev('(() => { const t = G.teams[G.turn]; if (G.phase !== "aim" || !t || !t.human || !G.aim) return 0; if (!window.__z) { window.__z = 1; Object.assign(G.aim, { pow: .8, active: true, set: true }); return 0; } window.__z = 0; throwNow(); return 1; })()')) await schlaf(200);
      const st = await h.ev('[G.phase, !!(G.teams[G.turn] && G.teams[G.turn].human), !!G.throwAnim]'); if (st[0] === 'end') { if (szene !== 'dauer') break; await h.ev(START({ wetter: 'wolken', saat: 12 + n })); await schlaf(1500); continue; }
      if (st[0] === 'aim' && st[1] && !st[2]) { if (!seit) seit = Date.now(); else if (Date.now() - seit > 900) { seit = 0; if (await fingerWurf(h, n, szene === 'weit')) { n++; leer = 0; } else { taub++; if (++leer > 3) throw new Error('Zielen mit dem Finger geht nicht mehr'); } } } else seit = 0;
      await schlaf(100);
    }
    if (szene === 'netz') throw new Error(riss ? `Partie steht ${Math.round((Date.now() - riss) / 1000)} s nach stillem Abriss noch` : 'zu wenig gespielt');
    if (process.env.FOTO) await h.p.screenshot({ path: path.join(OUT, `${szene}-${S.name}-${saat}.png`) });
    const steht = await h.p.evaluate(() => { window.__M.an = false; return performance.now() - (window.__M.letzt || 0); }); const k1 = await kennzahl(h); await h.cdp.send('HeapProfiler.collectGarbage'); const k2 = await kennzahl(h), M = await h.p.evaluate(() => ({ L: window.__M.L, n: window.__M.n, maler: window.__M.maler, lang: window.__M.lang, fehler: window.__M.fehler })); M.n.grund = h.p.post.grund - post0.grund; M.n.ziel = h.p.post.aim - post0.aim;
    if (steht > 2000) throw new Error(`Bild steht seit ${(steht / 1000).toFixed(1)} s`);   // sonst wäre ein Einfrieren am Ende unsichtbar, weil nur fertige Bilder zählen
    const alle = M.n.alle || 0; if (n < 2 || alle < 3) throw new Error(`zu wenig gespielt (${n} eigene, ${alle} Würfe gesamt)`);
    if (szene === 'weit' && !M.maler && !M.L.some(l => l[6])) throw new Error('keine Bodenkachel gezählt, die Szene misst nichts');
    return auswerten(M, { weit: szene === 'weit', sek: (Date.now() - t0) / 1000, w: n, taub, task: (k1.TaskDuration - k0.TaskDuration) * 1000, heap: (k2.JSHeapUsedSize - k0.JSHeapUsedSize) / 1e6, dom: k2.Nodes - k0.Nodes });
  } finally { await b.close(); if (gb) await gb.close(); }
}
const qu = (a, p) => a.length ? a.slice().sort((x, y) => x - y)[Math.min(a.length - 1, Math.floor(a.length * p))] : 0;
function auswerten(M, z) {
  const r = { Wuerfe: z.w, 'Fehler': M.fehler.length, 'Finger ohne Wirkung': z.taub, fehlertext: [...new Set(M.fehler)].slice(0, 5) }, ms = z.sek * 1000, B = M.L.length || 1;
  for (const ph of ['zielen', 'abwurf', 'rollen', 'ruhe']) { const L = M.L.filter(l => l[0] === ph); if (L.length < 20) continue; const s = L.reduce((a, l) => a + l[1], 0) / 1000;
    r[`${ph}: Arbeit je Bild (ms)`] = qu(L.map(l => l[2]), .5); r[`${ph}: Arbeit, langsamste 5 % (ms)`] = qu(L.map(l => l[2]), .95);
    r[`${ph}: Hänger je 100 Bilder`] = L.filter(l => l[2] > HAENGT).length * 100 / L.length; r[`${ph}: längstes Bild (ms)`] = Math.max(...L.map(l => l[2])); r[`${ph}: Stillstand über 0,25 s`] = L.filter(l => l[1] > 250).length;
    if (ph !== 'ruhe') r[`${ph}: Zeichenbefehle je Bild`] = qu(L.map(l => l[4]), .5); r[`${ph}: gemalte Punkte je Bild (Mio.)`] = qu(L.map(l => l[5]), .5) / 1e6; r[`${ph}: Bilder/s am Rechner`] = L.length / s;
    if (z.weit && ph === 'rollen') { r['rollen: Bodenkacheln je 100 Bilder'] = L.reduce((a, l) => a + l[6], 0) * 100 / L.length; r['rollen: Bodenkacheln höchstens je Bild'] = Math.max(...L.map(l => l[6])); } }
  r['Rechenzeit je Sekunde (ms)'] = z.task / z.sek; r['Rechenzeit je Bild (ms)'] = z.task / B;
  r['Aussetzer über 0,15 s je Minute'] = M.lang.filter(x => x > 150).length * 60000 / ms; r['längster Aussetzer (ms)'] = Math.max(0, ...M.lang);
  r['neue Leinwände je 100 Bilder'] = (M.n.leinwand || 0) * 100 / B; if (M.n.grund) r['Online-Nachrichten je Minute (ohne Zielen)'] = M.n.grund * 60000 / ms; if (M.n.ziel) { const zs = M.L.filter(l => l[0] === 'zielen').reduce((a, l) => a + l[1], 0) / 1000; r['Ziel-Nachrichten je Sekunde Zielen'] = M.n.ziel / Math.max(1, zs); }
  r['aufs Handy geschrieben (KB je Minute)'] = (M.n.menge || 0) / 1000 * 60000 / ms; for (const k of ['abfragen', 'merken']) r[`${NAMEN[k]} je Minute`] = (M.n[k] || 0) * 60000 / ms;
  r['Speicher mehr (MB)'] = z.heap; r['Seiten-Elemente mehr'] = z.dom;
  const wurf = M.L.filter(l => l[0] === 'rollen'), d = Math.floor(wurf.length / 3); if (d > 200 && !z.weit) r['Nachlassen (letztes zu erstem Drittel)'] = qu(wurf.slice(-d).map(l => l[2]), .5) / Math.max(.1, qu(wurf.slice(0, d).map(l => l[2]), .5));
  return r;
}
// ---- Grenzwerte: rot = nicht einreichen (nur wenn alle neuen Läufe schlechter sind als alle alten), gelb = ansehen. „langsamste 5 %“ schwankt zu stark und wird höchstens gelb. [Name, wie viel mal mehr ist rot, kleinster Abstand, der überhaupt zählt]
const REGELN = [[/Arbeit je Bild/, 1.25, .8], [/langsamste 5 %/, 1.4, 4], [/^Rechenzeit je Bild/, 1.25, 3], [/Hänger je/, 1.6, 2], [/Stillstand/, 1.5, 1.5], [/Aussetzer über/, 1.6, 2.5], [/längster Aussetzer/, 2, 400], [/Zeichenbefehle/, 1.25, 15], [/gemalte Punkte/, 1.25, .15], [/neue Leinwände/, 2, 20], [/Bodenkacheln je 100/, 1.5, 17], [/Bodenkacheln höchstens/, 1.5, 2.5], [/Online-Nachrichten/, 1.3, 6], [/Ziel-Nachrichten/, 1.4, 1.2], [/aufs Handy geschrieben/, 1.5, 100], [/Server-Abfragen/, 1.5, 4], [/Speichern/, 2, 15], [/Speicher mehr/, 1.5, 15], [/Seiten-Elemente/, 1.5, 500], [/Nachlassen/, 1.25, .2]];
const NAMEN = { abfragen: 'Server-Abfragen', merken: 'Speichern aufs Handy' }, HAENGT = 25;   // Arbeit in ms, ab der ein Bild als Hänger zählt (gebremst gemessen)
const mitte = a => { const s = a.slice().sort((x, y) => x - y), n = s.length; return n % 2 ? s[n >> 1] : (s[n / 2 - 1] + s[n / 2]) / 2; };
function urteil(A, N, szene) {   // auto: Wie viel gemalt wird, hängt dort davon ab, welche Schärfe die Automatik wählt, deshalb höchstens gelb. Arbeitszeit, Hänger und Aussetzer bleiben rot
  const Z = [], namen = [...new Set([...A, ...N].flatMap(r => Object.keys(r)))].filter(k => k !== 'fehlertext');
  for (const k of namen) { const a = A.map(r => r[k]).filter(x => x != null), n = N.map(r => r[k]).filter(x => x != null); if (!a.length || !n.length) continue; const ma = mitte(a), mn = mitte(n); let u = '';
    if (k === 'Fehler') u = Math.max(...n) > Math.max(...a) ? 'rot' : ''; else if (k === 'Finger ohne Wirkung') u = mn > ma + 1 ? 'rot' : Math.max(...n) > Math.max(...a) ? 'gelb' : '';
    else if (/Zeichenbefehle/.test(k) && mn < ma * .6) u = 'gelb';   // malt plötzlich viel weniger: fehlt etwas auf dem Bild?
    else if (/Bilder\/s/.test(k)) u = mn < ma * .75 && Math.max(...n) < Math.min(...a) ? 'rot' : '';
    else { const R = REGELN.find(r => r[0].test(k)); if (R) { const viel = mn > ma * R[1] && mn - ma > R[2]; u = viel && Math.min(...n) > Math.max(...a) && !/langsamste/.test(k) && !(szene === 'auto' && /gemalte Punkte/.test(k)) ? 'rot' : viel || (mn > ma * (1 + (R[1] - 1) / 2) && mn - ma > R[2]) ? 'gelb' : ''; } }
    Z.push({ k, alt: ma, neu: mn, u, a, n }); }
  return Z;
}
const zahl = x => Math.abs(x) >= 100 ? x.toFixed(0) : Math.abs(x) >= 10 ? x.toFixed(1) : x.toFixed(2);
async function main() {
  fs.mkdirSync(OUT, { recursive: true }); const A = await seite(ALT, false), N = await seite(NEU, true); let rot = 0;
  for (const szene of SZENEN.split(',')) {
    if (szene === 'netz') { let t = '', gut = false; for (let v = 0; v < 2 && !gut; v++) try { t = `geht nach ${Math.round((await lauf(szene, N, N, 11 + v)).weiter)} s weiter`; gut = true; } catch (e) { t = e.message.split('\n')[0]; console.log('   netz: ' + t); }
      const md = `## netz: ${gut ? 'GRÜN' : 'ROT: nicht einreichen'}\nv${N.name} nach stillem Verbindungsabriss: ${t}\n`; if (!gut) { rot++; console.log('::error::netz: ' + t); } console.log('\n' + md); fs.writeFileSync(path.join(OUT, 'netz.md'), md); fs.writeFileSync(path.join(OUT, 'netz.json'), JSON.stringify({ szene, neu: N.name, kopf: gut ? 'GRÜN' : 'ROT', Z: [], t })); if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, md + '\n'); continue; }
    const E = { alt: [], neu: [] }, paare = szene === 'dauer' ? 1 : +PAARE; let abbruch = '', wackel = '';
    const einer = async (w, i) => {
      let r = null; for (let v = 0; v < 2 && !r; v++) try { r = await lauf(szene, w === 'alt' ? A : N, A, 11 + i * 7); } catch (e) { console.log(`   ${w}: ${e.message.split('\n')[0]}`); if (!v) wackel = `${w === 'alt' ? 'Alte' : 'Neue'} Fassung brauchte einen zweiten Anlauf: ${e.message.split('\n')[0]}`; else abbruch = `${w === 'alt' ? 'Alte' : 'Neue'} Fassung: ${e.message.split('\n')[0]}`; }
      if (r) { E[w].push(r); console.log(`   ${szene} ${w} ${i + 1}/${paare}: ${r.Wuerfe} Würfe, Rechenzeit je Bild ${zahl(r['Rechenzeit je Bild (ms)'])} ms`); }
    };
    // Ab vier Kernen laufen alt und neu gleichzeitig: halbe Zeit, und eine Schwankung des Rechners trifft beide
    for (let i = 0; i < paare; i++) { const F = i % 2 ? ['neu', 'alt'] : ['alt', 'neu']; if (ZUGLEICH) await Promise.all(F.map(w => einer(w, i))); else for (const w of F) await einer(w, i); }
    const Z = E.alt.length && E.neu.length ? urteil(E.alt, E.neu, szene) : [], R = Z.filter(z => z.u === 'rot'), Y = Z.filter(z => z.u === 'gelb'); if (R.length || abbruch) rot++;
    const kopf = abbruch ? `NICHT MESSBAR: ${abbruch}` : R.length ? 'ROT: nicht einreichen' : Y.length || wackel ? 'GELB: bitte ansehen' : 'GRÜN', bild = { rot: '🔴', gelb: '🟡', '': '' };
    const zeig = Z.filter(z => z.u || /Arbeit je Bild|Hänger je|Aussetzer|Rechenzeit je Bild|Nachrichten|geschrieben|Bodenkacheln|Wuerfe/.test(z.k));
    const md = [`## ${szene}: ${kopf}`, `v${A.name} gegen v${N.name}, je ${paare} Läufe, ${bremseIn(szene)}-fach gebremst`, '', `| | v${A.name} | v${N.name} | |`, '|---|---|---|---|', ...zeig.map(z => `| ${z.k} | ${zahl(z.alt)} | ${zahl(z.neu)} | ${bild[z.u]} |`), '', ...(wackel ? ['- ' + wackel] : []), ...[...new Set(E.neu.flatMap(r => r.fehlertext))].map(f => '- Fehler: ' + f)].join('\n') + '\n';
    fs.writeFileSync(path.join(OUT, szene + '.json'), JSON.stringify({ szene, alt: A.name, neu: N.name, kopf, Z, E }, null, 1)); fs.writeFileSync(path.join(OUT, szene + '.md'), md); console.log('\n' + md);
    if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, md + '\n'); for (const z of R) console.log(`::error::${szene}: ${z.k} ${zahl(z.alt)} -> ${zahl(z.neu)}`);
  }
  A.zu(); N.zu(); process.exit(rot ? 1 : 0);
}
main().catch(e => { console.log('::error::' + (e.stack || e)); process.exit(2); });
