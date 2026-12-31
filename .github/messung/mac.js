// Vorübergehend: Wo bleibt im Maler die Zeit? node mac.js BROWSER FALL(ohne|mit Vergleich)
const pw = require('playwright'), fs = require('fs'), path = require('path'), http = require('http');
const R = path.join(__dirname, '../..'), B = process.argv[2], MIT = process.argv[3] === 'mit', schlaf = ms => new Promise(r => setTimeout(r, ms));
const T0 = fs.readFileSync(path.join(R, '.github/pruefung/tempo.js'), 'utf8'), START = eval(T0.slice(T0.indexOf('const START = ') + 14, T0.indexOf('// Szene weit:')).trim().replace(/;$/, ''));
const M0 = fs.readFileSync(path.join(R, '.github/pruefung/maler.js'), 'utf8'), VERGLEICH = eval(M0.slice(M0.indexOf('const VERGLEICH = ') + 18, M0.indexOf("srv.listen(0, '127")).trim().replace(/;$/, ''));
let s = fs.readFileSync(path.join(R, 'index.html'), 'utf8'); const ein = (a, b) => { if (s.split(a).length !== 2) throw new Error('Stelle fehlt: ' + a); s = s.replace(a, () => b); };
ein('window.__draw = draw;', 'window.__draw = draw;\nwindow.__ev = s => eval(s);');
ein("const t0 = performance.now(); if (m.neu) { artKey = ''", "const t0 = performance.now(), zt = [['wartet', Date.now() - m.los]]; let zl = t0; const Zt = n => { const x = performance.now(); zt.push([n, Math.round(x - zl)]); zl = x; }; if (m.neu) { artKey = ''");
ein('    artBau(m.bau[2], m);\n', "    artBau(m.bau[2], m); Zt('art');\n"); ein("PAL = palette(); langsam(t0);", "Zt('strecke'); PAL = palette(); Zt('palette'); langsam(t0);");
ein("while (!bauBild(o) && performance.now() < bis) { BAU.warte.clear(); await warte(8); } }", "let w = 0; while (!bauBild(o) && performance.now() < bis) { w++; BAU.warte.clear(); await warte(8); } Zt('haus ' + o[1] + (w ? ' x' + w : '')); }");
ein('ms: performance.now() - t0 }); weiter();', 'ms: performance.now() - t0, zt }); weiter();'); ein("M.w.postMessage({ t: 'strecke',", "M.w.postMessage({ los: Date.now(), t: 'strecke',"); ein("M.ab = m.abdruck; M.zeit = m.ms;", "M.ab = m.abdruck; M.zeit = m.ms; M.zt = m.zt; M.nachher = Date.now() - M.los0;"); ein("}, 12000);\n}", "}, 60000); M.los0 = Date.now();\n}");
ein('const art = kopie(artVor', "const t1 = performance.now(); self.__bauMs = Math.round(t1 - t0a); const art = kopie(artVor");
ein("    const J = feldJetzt(m.tag), key = w + '|'", "    const t0a = performance.now(); const J = feldJetzt(m.tag), key = w + '|'"); ein("Zt('art');", "Zt('art (bauen ' + self.__bauMs + ')');");
const FALL = process.argv[4] || 'alt';
if (FALL === 'artcpu' || FALL === 'artcpu2') { ein("const P = OffscreenCanvasRenderingContext2D.prototype, d0", "{ const gc = OffscreenCanvas.prototype.getContext; OffscreenCanvas.prototype.getContext = function (a, o) { return gc.call(this, a, self.__artcpu ? Object.assign({ willReadFrequently: true }, o) : o); }; }\n  const P = OffscreenCanvasRenderingContext2D.prototype, d0");
  ein("if (key !== artKey && !(artVor && artVor.key === key)) artVor = { key, art: ART.build(w, m.time, J) };", "self.__artcpu = true; try { if (key !== artKey && !(artVor && artVor.key === key)) artVor = { key, art: ART.build(w, m.time, J) }; } finally { self.__artcpu = false; }"); }
const srv = http.createServer((q, r) => { const n = path.normalize(decodeURIComponent(q.url.split('?')[0])); if (n === '/version.js') { r.writeHead(200); return r.end(''); } if (n === '/') { r.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); return r.end(s); } const f = path.join(R, n); if (fs.existsSync(f) && !fs.statSync(f).isDirectory()) { r.writeHead(200, { 'content-type': f.endsWith('.webp') ? 'image/webp' : 'application/octet-stream' }); return fs.createReadStream(f).pipe(r); } r.writeHead(404); r.end(); });
srv.listen(0, '127.0.0.1', async () => { const b = await pw[B].launch();
  for (const [ger, w, h, d] of [['Handy', 360, 780, 2]]) {
    const p = await (await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: d, hasTouch: ger !== 'PC', serviceWorkers: 'block' })).newPage(); p.on('console', m => { if (/Fleu herut/.test(m.text())) console.log(m.text().slice(0, 200)); }); await p.route(u => /^(https?|wss?):$/.test(u.protocol) && u.hostname !== '127.0.0.1', r => r.abort());
    await p.goto(`http://127.0.0.1:${srv.address().port}/`); await p.waitForFunction(() => window.__ev && window.__fleu); const ev = s => p.evaluate(s => __ev(s), s); for (let i = 0; i < 150 && !await ev('MAL.bereit || MAL.aus'); i++) await schlaf(100);
    for (const [wetter, saat] of [['sonne', 12], ['wolken', 58], ['regen', 27], ['schnee', 41]]) {
      const t = Date.now(); await ev(START({ wetter, saat })); const t1 = Date.now(); let da = false; for (let i = 0; i < 600 && !da; i++) { await schlaf(100); da = await ev('MAL.aus || G.phase === "aim" && !VH.an && !G.course.imBau && MAL.fertig && !!LAND.basis && !LAND.basis.offen'); }
      const [z, ms, nach] = await ev('[MAL.zt, Math.round(MAL.zeit), MAL.nachher]'); console.log(FALL, MIT ? 'mit ' : 'ohne', ger, wetter, saat, '| Start', t1 - t, '| Strecke da nach', nach, 'im Maler', ms, '| alles gemalt', Date.now() - t, '|', (z || []).filter(x => x[1] > 25).map(x => x.join(' ')).join(', '));
      if (MIT) console.log('   Vergleich', JSON.stringify(await ev(VERGLEICH)));
    }
    await p.close();
  }
  await b.close(); srv.close(); });
