// Malt der Maler (zweiter Rechenkern, 18.44) wirklich, und malt er dasselbe wie das Spiel selbst? node maler.js webkit|chromium
// Aufgerufen wie im Browser mit version.js, also mit der Inhaltsrichtlinie: Sperrt die den Worker, fällt es hier auf. Rot: Maler aus, Fehler im Spiel oder ein anderes Bild.
const pw = require('playwright'), fs = require('fs'), path = require('path'), http = require('http');
const R = path.join(__dirname, '../..'), B = process.argv[2] || 'webkit', schlaf = ms => new Promise(r => setTimeout(r, ms));
const T0 = fs.readFileSync(path.join(__dirname, 'tempo.js'), 'utf8'), START = eval(T0.slice(T0.indexOf('const START = ') + 14, T0.indexOf('// Szene weit:')).trim().replace(/;$/, ''));
const H = 'window.__draw = draw;', s = fs.readFileSync(path.join(R, 'index.html'), 'utf8').replace(H, H + '\nwindow.__ev = s => eval(s);\nwindow.__neu = 0; { const o = document.createElement.bind(document); document.createElement = (n, x) => { if (n === "canvas" && !VH.an && G.phase === "intro") window.__neu++; return o(n, x); }; }');   // __neu: Leinwände, die erst nach dem Vorhang entstehen
const ART = { '.webp': 'image/webp', '.png': 'image/png', '.js': 'text/javascript' };
const srv = http.createServer((q, r) => { const n = path.normalize(decodeURIComponent(q.url.split('?')[0])); if (n === '/') { r.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); return r.end(s); } const f = path.join(R, n); if (fs.existsSync(f) && !fs.statSync(f).isDirectory()) { r.writeHead(200, { 'content-type': ART[path.extname(f)] || 'application/octet-stream' }); return fs.createReadStream(f).pipe(r); } r.writeHead(404); r.end(); });
const VERGLEICH = `(async () => { const c = G.course, S = MAL.S, w0 = LAND.tiles, L = [...w0].slice(0, 6), daten = cv => { const q = document.createElement('canvas'); q.width = cv.width; q.height = cv.height; const g = q.getContext('2d', { willReadFrequently: true }); g.drawImage(cv, 0, 0); return g.getImageData(0, 0, q.width, q.height).data; };
  const anders = (a, b) => { const x = daten(a), y = daten(b); let v = 0; for (let i = 0; i < x.length; i++) if (i % 4 < 3 && Math.abs(x[i] - y[i]) > 12) v++; return v * 133 / x.length; }, sb = [], sl = [];
  MAL.an = false; G.paused = true; LAND.tiles = new Map(); LAND.basis = []; LAND.basis.offen = null;
  for (const [k, t] of [...S.T].slice(0, 8)) { const [x, y] = k.split('|').map(Number); let z; for (let i = 0; i < 400; i++) { z = bodenKachel(c, { x: 0, y: 0, k: S.k, a: S.a }, x, y); if (z.fertig) break; } sb.push(anders(t.cv, z.cv)); }
  for (const [, t] of L) { const T = {}; TEXPPM = t.b.ppm; for (const q of landTileGen(c, t.b, Math.round(t.x0 / t.b.TS), Math.round(t.y0 / t.b.TS), T, true)); TEXPPM = 0; sl.push(anders(t.cv, T.cv)); }
  LAND.tiles = w0; LAND.basis = null; G.paused = false; return { boden: sb.length, land: sl.length, max: Math.max(...sb, ...sl) }; })()`;
srv.listen(0, '127.0.0.1', async () => { const mangel = [], t0 = Date.now(); let wo = 'Start'; const bei = t => { wo = t; console.log(((Date.now() - t0) / 1000).toFixed(1) + ' s', t); }, b = await pw[B].launch();
  for (const [geraet, breite, hoehe, SZ] of [['Handy', 360, 780, [['sonne', 12], ['schnee', 27, 'mk'], ['regen', 27, 'lt'], ['nebel', 41]]], ['PC', 1280, 800, [['sonne', 12], ['wolken', 58]]]]) try {
    bei(geraet); const p = await (await b.newContext({ viewport: { width: breite, height: hoehe }, deviceScaleFactor: geraet === 'PC' ? 1 : 2, hasTouch: geraet !== 'PC', serviceWorkers: 'block' })).newPage();
    p.on('crash', () => mangel.push('Seite abgestürzt bei: ' + wo)); p.on('pageerror', e => mangel.push('Fehler im Spiel: ' + e.message)); p.on('console', m => { if (/Fleu herut/.test(m.text())) console.log(m.text().slice(0, 300)); }); await p.route(u => /^(https?|wss?):$/.test(u.protocol) && u.hostname !== '127.0.0.1', r => r.abort());
    await p.goto(`http://127.0.0.1:${srv.address().port}/?test=neu`); await p.waitForFunction(() => window.__ev && window.__fleu); const ev = s => p.evaluate(s => __ev(s), s);
    if (!await ev('!!document.querySelector("meta[http-equiv=Content-Security-Policy]")')) mangel.push('version.js mit der Inhaltsrichtlinie lief nicht');
    for (let i = 0; i < 150 && !await ev('MAL.bereit || MAL.aus'); i++) await schlaf(100);
    for (const [wetter, saat, haupt] of SZ) {
      bei(`${wetter} ${saat} ${haupt || ''} starten`); await ev(START({ wetter, saat, haupt })); await ev('window.__neu = 0'); bei('warten'); let da = false; for (let i = 0; i < 300 && !da; i++) { await schlaf(100); da = await ev('MAL.aus || G.phase === "aim" && !VH.an && !G.course.imBau && MAL.fertig && !!LAND.basis && !LAND.basis.offen'); }
      if (await ev('MAL.aus')) { mangel.push('Maler aus: ' + await ev('MAL.grund')); break; } if (!da) { mangel.push(`${wetter} ${saat}: nach 30 s nicht fertig`); continue; }
      const neu = await ev('window.__neu'); console.log('Leinwände nach dem Vorhang:', neu); if (neu > 60) mangel.push(`${wetter} ${saat}: ${neu} neue Leinwände gleich nach „Strecke wird geladen“, erlaubt 60. Sie gehören dahinter (vorhangWarm), sonst stockt der Spielstart (S24, 31.12.2026: rund 300)`);
      bei('vergleichen'); const r = await ev(VERGLEICH); console.log(B, wetter, saat, haupt || '', JSON.stringify(r)); if (!r.boden || !r.land) mangel.push(`${wetter} ${saat}: keine Kacheln`); if (!(r.max < 1)) mangel.push(`${wetter} ${saat}: ${r.max.toFixed(1)} % der Punkte sehen anders aus`);
    }
  } catch (e) { mangel.push(String(e.stack || e)); }
  await b.close(); srv.close(); for (const m of mangel) console.log(`::error::Maler in ${B}: ${m}`); console.log(mangel.length ? 'ROT' : 'GRÜN'); process.exit(mangel.length ? 1 : 0); });
