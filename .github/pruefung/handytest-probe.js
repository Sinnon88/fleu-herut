// Misst handytest.html richtig? Öffnet die Seite in einem nachgestellten Handy und verlangt, dass absichtliche Fehler auffallen und gleiche Fassungen nicht.
//   node handytest-probe.js [chromium|webkit] [gleich,langsam,fehler,gefangen,steht,stress,lahm]     Server gesperrt, es wird nichts gesendet. Bilder: out/handytest/
const pw = require('playwright'), http = require('http'), fs = require('fs'), path = require('path');
const [, , BR = 'chromium', NUR = ''] = process.argv, W = path.join(__dirname, '../..'), OUT = path.join(W, 'out/handytest'); fs.mkdirSync(OUT, { recursive: true });
const ART = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.webp': 'image/webp', '.png': 'image/png', '.ogg': 'audio/ogg', '.mp3': 'audio/mpeg', '.json': 'application/json' };
// Der Fehler steckt nur in der Fassung „neu“ (18.42), alt ist 18.43. „gleich“ misst 18.43 gegen eine Kopie von sich selbst
const warte = 'const __w = ms => { const t = performance.now(); while (performance.now() - t < ms); };';
const PROBEN = {
  gleich: ['bVergleich', '', t => !/ist hier langsamer/.test(t) && !/Fehler/.test(t)],
  langsam: ['bVergleich', warte + '{ const d = draw; draw = () => { d(); __w(45); }; }', t => /ist hier langsamer/.test(t)],
  fehler: ['bVergleich', 'setInterval(() => { if (G.teams.length) null.x; }, 4000);', t => /Fehler im Spiel/.test(t)],
  gefangen: ['bVergleich', '{ const d = draw; let n = 0; draw = () => { if (++n % 200 === 0) throw new Error("Probe"); d(); }; }', t => /Fehler im Spiel/.test(t)],
  steht: ['bVergleich', warte + 'setInterval(() => { if (G.throwAnim) __w(3500); }, 5000);', (t, v) => /mehr Hänger beim Wurf|weniger Bilder beim Wurf/.test(t) && /\/(3[4-9]|[4-9]\d)\d\d/.test(v)],
  stress: ['bStress', '', t => !/lässt mit der Zeit nach|Fehler|Speicher wächst/.test(t)],
  lahm: ['bStress', warte + '{ const d = draw, t0 = performance.now(); draw = () => { d(); __w((performance.now() - t0) / 1000); }; }', t => /lässt mit der Zeit nach/.test(t)],
};
(async () => {
  const srv = http.createServer((q, r) => { let n = path.normalize(decodeURIComponent(q.url.split('?')[0])).replace('/versionen/99.1/', '/versionen/18.43/'); const f = path.join(W, n); if (!f.startsWith(W + path.sep) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'content-type': ART[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r); });
  await new Promise(z => srv.listen(0, '127.0.0.1', z)); const U = `http://localhost:${srv.address().port}/handytest.html`; let schlecht = 0;
  for (const [name, [knopf, stoer, soll]] of Object.entries(PROBEN)) {
    if (NUR && !NUR.split(',').includes(name)) continue;
    const b = await pw[BR].launch(process.env.CHROME && BR === 'chromium' ? { executablePath: process.env.CHROME } : {}), iph = BR === 'webkit', cx = await b.newContext({ ...(iph ? { userAgent: pw.devices['iPhone 13'].userAgent } : {}), viewport: { width: 360, height: 780 }, deviceScaleFactor: 1, hasTouch: true, serviceWorkers: 'block', locale: 'de-DE' }), p = await cx.newPage(); let raus = 0, eigen = [];
    p.on('pageerror', e => eigen.push(e.message)); await p.route(u => u.hostname !== 'localhost', r => { raus++; r.abort(); });
    const st = stoer && knopf === 'bVergleich' ? `if (window.FLEU_VER === "v18.42") { ${stoer} }` : stoer; await p.addInitScript(s => { if (window === top) { window.__stoer = s; localStorage.setItem('fleu4_probe', 'echt'); } }, st);
    await p.goto(`${U}?neu=${name === 'gleich' ? '99.1' : '18.42'}&alt=18.43&sek=${process.env.SEK || 30}&stress=${process.env.STRESS || 90}`); await p.waitForFunction(() => window.__bereit); if (name === 'gleich') await p.screenshot({ path: path.join(OUT, `${BR}-start.png`), fullPage: true });
    if (iph) {   // iPhone: ohne Modell startet nichts, dann eintragen
      await p.click('#' + knopf); if (!/Modell/.test(await p.textContent('#abbruch')) || await p.isVisible('#lauf')) { schlecht++; console.log('::error::iPhone startet ohne Modell'); }
      await p.fill('#name', 'iPhone 13');
    }
    await p.click('#' + knopf); await p.waitForTimeout(12000); await p.screenshot({ path: path.join(OUT, `${BR}-${name}-lauf.png`) });
    await p.waitForFunction(() => !document.getElementById('ergebnis').hidden || !document.getElementById('abbruch').hidden, null, { timeout: 600000 });
    const t = await p.evaluate(() => document.getElementById('abbruch').hidden ? document.getElementById('urteil').textContent : 'ABBRUCH ' + document.getElementById('abbruch').textContent), voll = await p.evaluate(() => letzter && letzter.text), sp = await p.evaluate(() => Object.keys(localStorage).filter(k => k.startsWith('fleu4_')).join());
    await p.screenshot({ path: path.join(OUT, `${BR}-${name}.png`), fullPage: true });
    const ok = soll(t, voll || '') && !/^ABBRUCH/.test(t) && sp === 'fleu4_probe' && !raus && voll.length < 1000 && (name === 'fehler' || !eigen.length); if (!ok) { schlecht++; console.log(`::error::Handytest-Probe „${name}“: ${t}`); }
    console.log(`${ok ? 'ok  ' : 'FEHL'} ${name} (Server-Zugriffe ${raus}, Speicher ${sp}, ${voll ? voll.length : 0} Zeichen${eigen.length ? ', Seitenfehler ' + eigen[0] : ''})\n${voll}\n`); await b.close();
  }
  srv.close(); process.exit(schlecht ? 1 : 0);
})().catch(e => { console.log('::error::' + (e.stack || e)); process.exit(2); });
