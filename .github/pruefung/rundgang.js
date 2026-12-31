// Derselbe Rundgang wie im iPhone-Simulator, aber ohne Mac: node rundgang.js webkit|chromium gross|klein|ipad [kurz|lang]
// WebKit ist die Technik hinter Safari und der iPhone-App. Der Server des Spiels ist gesperrt, es entstehen also keine echten Daten.
// Vorher packen: bash app-shell/native/ios/simtest-packen.sh. Bilder und Protokoll: out/rundgang/
const pw = require('playwright'), fs = require('fs'), path = require('path'), server = require('./server.js');
const [, , browser = 'webkit', geraet = 'gross', umfang = 'lang'] = process.argv;
const GR = { gross: [440, 956, 2], klein: [375, 667, 2], ipad: [1032, 1376, 1] }[geraet];
const NUR_MAC = new Set(['online', 'apple', 'google', 'share', 'maler']);   // braucht den echten Server oder die App selbst
const WURZEL = path.join(__dirname, '../..'), OUT = path.join(WURZEL, 'out/rundgang'); fs.mkdirSync(OUT, { recursive: true });
const schlaf = ms => new Promise(r => setTimeout(r, ms));
(async () => {
  const S = await server(), zeilen = [], mangel = [], t00 = Date.now();
  const b = await pw[browser].launch(), ctx = await b.newContext({ viewport: { width: GR[0], height: GR[1] }, deviceScaleFactor: GR[2], hasTouch: true, serviceWorkers: 'block', locale: 'de-DE' });
  const p = await ctx.newPage(); await p.route(u => u.hostname !== 'localhost', r => r.abort());   // sperrt in WebKit auch blob:, der Maler bleibt hier also aus: Die Linux-Fassung von WebKit stürzt mit ihm ab, die von Apple nicht. Geprüft wird er mit maler.js und im iPhone-Simulator
  p.on('console', m => { const t = m.text(); if (t.startsWith('SIMTEST')) zeilen.push(t); });
  p.on('crash', () => mangel.push('Seite abgestürzt'));
  const warte = async (re, max) => { const t0 = Date.now(); while (Date.now() - t0 < max * 1000) { if (zeilen.some(z => re.test(z))) return true; await schlaf(100); } return false; };
  await p.goto(S.url); if (!await warte(/READY/, 60)) mangel.push('Spiel startet nicht');
  let n = 0;
  for (const z of fs.readFileSync(path.join(WURZEL, `app-shell/native/ios/simtest-${umfang}.txt`), 'utf8').split('\n')) {
    if (!z.trim() || z.startsWith('#')) continue;
    const [act, arg, foto, wart] = z.trim().split(/\s+/); n++; if (NUR_MAC.has(act)) continue;
    const t0 = Date.now(); S.schritt = `${n} ${act} ${arg === '-' ? '' : arg}`;
    const bis = /^bis:(.+):(\d+)$/.exec(wart);
    if (bis) { if (!await warte(new RegExp('SIMTEST ' + bis[1].replace(/_/g, ' ')), +bis[2])) mangel.push(`„${bis[1]}“ kam nicht in ${bis[2]} s`); await schlaf(1000); }
    else if (wart[0] === '+') { if (!await warte(new RegExp(`DONE ${n}$`), 120)) mangel.push(`Schritt ${n} (${act} ${arg}) meldet sich nicht`); await schlaf(300); }
    else await schlaf(+wart * 1000);
    if (foto !== '-') await p.screenshot({ path: path.join(OUT, `${browser}-${geraet}-${foto}.jpg`), type: 'jpeg', quality: 85 });
    console.log(n, act, arg, ((Date.now() - t0) / 1000).toFixed(1) + ' s');
  }
  console.log('Maler:', await p.evaluate(() => window.__ev("typeof MAL === 'undefined' ? 'gibt es nicht' : MAL.aus ? 'aus: ' + MAL.grund : MAL.bereit ? 'an' : 'nicht bereit'")).catch(e => e.message));   // der zweite Rechenkern (18.44)
  await b.close(); S.zu();
  fs.writeFileSync(path.join(OUT, `${browser}-${geraet}.log`), zeilen.join('\n') + '\n');
  mangel.push(...zeilen.filter(z => /^SIMTEST (ERR|FEHLT|MANGEL)|ZU BREIT|RAGT RAUS/.test(z)));
  if (!zeilen.some(z => /SIMTEST FERTIG/.test(z))) mangel.push('Rundgang nicht bis zum Ende gekommen');
  console.log(zeilen.filter(z => /KARTE|TUT|SPIEL ende|WURF|LEISTUNG|FERTIG/.test(z)).join('\n'));
  console.log(`${browser} ${geraet} ${umfang}: ${Math.round((Date.now() - t00) / 1000)} s, ${mangel.length} Mängel`);
  for (const m of mangel) console.log(`::error::${browser} ${geraet}: ${m}`);
  process.exit(mangel.length ? 1 : 0);
})().catch(e => { console.log('::error::' + (e.stack || e)); process.exit(1); });
