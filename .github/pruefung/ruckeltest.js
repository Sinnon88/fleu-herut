// Prüft den Knopf „Ruckel-Test“ (18.44): nur für Admins oder nach siebenmal Tippen auf die Version zu sehen, lässt Konto und Speicher in Ruhe, schickt genau einen Bericht und nennt einen absichtlichen Hänger beim Namen.
//   node ruckeltest.js [chromium|webkit]
const pw = require('playwright'), fs = require('fs'), path = require('path'), http = require('http');
const R = path.join(__dirname, '../..'), B = process.argv[2] || 'chromium', H = 'window.__draw = draw;';
const s0 = fs.readFileSync(path.join(R, 'index.html'), 'utf8').replace(H, H + '\nwindow.__ev = s => eval(s);\nif (window.__ruck) { const o = doThrow; doThrow = function absichtlich(...a) { const t = performance.now(); while (performance.now() - t < 200); return o(...a); }; }' + (B === 'webkit' ? '\nmalerAus("Prüfung");' : ''));
const srv = http.createServer((q, r) => { const n = path.normalize(decodeURIComponent(q.url.split('?')[0])); if (n === '/') { r.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); return r.end(s0); } const f = path.join(R, n); if (fs.existsSync(f) && !fs.statSync(f).isDirectory()) { r.writeHead(200); return fs.createReadStream(f).pipe(r); } r.writeHead(404); r.end(); });
const mangel = [], soll = (ok, t) => { console.log(ok ? 'ok  ' : 'ROT ', t); if (!ok) mangel.push(t); };
srv.listen(0, async () => {
  const b = await pw[B].launch(), p = await (await b.newContext({ viewport: { width: 390, height: 800 }, deviceScaleFactor: 2, hasTouch: true, serviceWorkers: 'block' })).newPage(), post = [], fremd = [];
  let test = false; p.on('pageerror', e => mangel.push('Fehler im Spiel: ' + e.message));
  await p.route(u => u.hostname !== 'localhost', (r, q) => { if (test) fremd.push(q.url()); if (/send_feedback/.test(q.url())) { post.push(JSON.parse(q.postData())); return r.fulfill({ status: 200, headers: { 'access-control-allow-origin': '*' }, contentType: 'application/json', body: 'null' }); } return r.request().method() === 'OPTIONS' ? r.fulfill({ status: 200, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' } }) : r.abort(); });
  await p.addInitScript(() => { window.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'android', isPluginAvailable: () => false, Plugins: {} }; });
  await p.goto(`http://localhost:${srv.address().port}/`); const da = () => p.waitForFunction(() => window.__ev && window.__fleu); await da(); await p.waitForTimeout(1500);
  soll(await p.isHidden('#bRuck'), 'Knopf für Spieler unsichtbar');
  await p.evaluate(() => __ev('PUSH.st = { admin: false, android: {} }; ruckZeig()')); soll(await p.isHidden('#bRuck'), 'Knopf ohne Admin-Recht unsichtbar');
  await p.evaluate(() => { __ev('PUSH.st = { admin: true, android: {} }; ruckZeig()'); localStorage.setItem('fleu4_probe', '"bleibt"'); }); soll(await p.isVisible('#bRuck'), 'Knopf für Admins sichtbar');
  await p.evaluate(() => __ev('cloudLoggedOut()')); soll(await p.evaluate(() => document.getElementById('bRuck').hidden), 'Knopf nach dem Abmelden weg');
  const tipp = k => p.evaluate(k => { for (let i = 0; i < k; i++) document.getElementById('titleVer').click(); }, k); await tipp(6); soll(await p.isHidden('#bRuck'), 'sechsmal auf die Version getippt: noch unsichtbar'); await tipp(1); soll(await p.isVisible('#bRuck'), 'siebenmal getippt: sichtbar, auch ohne Admin-Konto');
  await p.evaluate(() => __ev('PUSH.st = { admin: true, android: {} }; ruckZeig()'));
  if (process.env.BILD) { await p.locator('#bRuck').scrollIntoViewIfNeeded(); await p.screenshot({ path: process.env.BILD + '1.png' }); }
  const vorher = await p.evaluate(() => JSON.stringify(Object.entries(localStorage).sort())); test = true;
  await Promise.all([p.waitForNavigation(), p.click('#bRuck')]); await da(); soll(await p.evaluate(() => !localStorage.getItem('fleu4_probe') && !__ev('Cloud.on')), 'Test läuft mit leerem Speicher und ohne Konto');
  await p.waitForFunction(() => window.__ruckFertig, null, { timeout: 180000 }); const t = await p.evaluate(() => __ruckBericht); console.log('\n' + t + '\n');
  if (process.env.BILD) await p.screenshot({ path: process.env.BILD + '2.png' });
  soll(post.length === 1 && post[0].p_text === t && t.length <= 1000, `genau ein Bericht, ${t.length} Zeichen`); soll(fremd.every(u => /send_feedback/.test(u)), 'sonst nichts an den Server'); soll(!/Fehler:/.test(t), 'kein Fehler im Ablauf');
  soll(/\n2\d\d Wurf( mit Zoomen)?\+0\.\ds Code/.test(t) || B === 'webkit' && /\n2\d\d Wurf/.test(t), 'absichtlicher Hänger von 200 ms beim Wurf gefunden, Ursache „Code“'); soll(/, [2-6] Würfe/.test(t), 'mindestens zwei Würfe');
  test = false; await Promise.all([p.waitForNavigation(), p.getByText('Zurück zum Spiel').click()]); await da(); const nach = await p.evaluate(() => [JSON.stringify(Object.entries(localStorage).sort()), !!window.__ruck]);
  soll(!nach[1], 'danach wieder das normale Spiel'); const a = new Map(JSON.parse(vorher)), n = new Map(JSON.parse(nach[0])), anders = [...new Set([...a.keys(), ...n.keys()])].filter(k => k !== 'fleu_malerTod' && a.get(k) !== n.get(k));   // fleu_malerTod schreibt das normale Spiel bei jedem Verlassen der Seite
  soll(!anders.length, 'Speicher unverändert ' + anders.join(' '));
  await b.close(); srv.close(); console.log(mangel.length ? '\nROT\n' + mangel.join('\n') : '\nGRÜN'); process.exitCode = mangel.length ? 1 : 0;
});
