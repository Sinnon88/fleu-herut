// Viele Zufallsstrecken aufbauen und nach Fehlern absuchen: node strecken.js von bis   (vorher simtest-packen.sh)
// Gleiche Nummer = gleiche Strecke, das Ergebnis schwankt also nicht. Vereinzelte Schönheitsfehler sind bekannt und erlaubt,
// häufen sie sich oder ist etwas wirklich kaputt, wird der Lauf rot.
const { chromium } = require('playwright'), fs = require('fs'), path = require('path'), server = require('./server.js');
const von = +process.argv[2] || 0, bis = +process.argv[3] || 30, n = bis - von;
const REGELN = fs.readFileSync(path.join(__dirname, 'strecken-regeln.js'), 'utf8');
const NIE = /^(FEHLER|NaN|Baum auf Straße|Hof auf Straße|Weg kreuzt die Straße|Höfe überlappen|Gebäude fehlt|Bilder fehlen)/;
const JE_ART = Math.max(2, Math.ceil(n * 0.07)), GESAMT = Math.max(4, Math.ceil(n * 0.2));   // Stand 18.42: 12 Funde auf 120 Strecken
(async () => {
  const S = await server(), b = await chromium.launch(), t0 = Date.now();
  const p = await (await b.newContext({ viewport: { width: 360, height: 640 }, serviceWorkers: 'block' })).newPage();
  const art = {}, mel = (a, wo) => (art[a] = art[a] || []).push(wo);
  p.on('pageerror', e => mel('FEHLER', e.message)); await p.route(u => u.hostname !== 'localhost', r => r.abort());
  await p.goto(S.url); await p.waitForFunction(() => window.__ev && window.SimKarten); await p.waitForTimeout(600);
  await p.evaluate(() => { window.requestAnimationFrame = () => 0; });
  for (let s = von; s < bis; s++) {
    const seed = (s * 7919 + 13) % 1000003, leg = [500, 1500, 1000, 2000, 1500, 2500, 3000, 4000][s % 8], wetter = ['sonne', 'wolken', 'regen', 'schnee'][s % 4], nv = (s >> 2) % 2 === 1;
    const r = await p.evaluate(([seed, leg, wetter, nv, regeln]) => {
      try {
        if (nv) SimKarten.sponsorenAn(); else SimKarten.sponsorenWieder();
        const c = SimKarten.start(seed, leg, wetter), R = window.__ev(regeln);
        if (!c.mk) R.Q.push(['Gebäude fehlt: Markt', 0, 0, '']);
        return { Q: R.Q, turm: !!c.lt };
      } catch (e) { return { Q: [['FEHLER', 0, 0, String(e.stack).slice(0, 300)]] }; }
    }, [seed, leg, wetter, nv, REGELN]);
    for (const q of r.Q) mel(q[0], `Strecke ${seed}, ${leg} m, ${wetter}${nv ? ', NV' : ''}: bei ${q[1]} m, ${q[2]} m neben der Mitte ${q[3]}`);
  }
  // Alle Bilder, auf die sich Gebäude und Höfe beziehen, müssen in der App liegen
  const da = new Set(fs.readdirSync(path.join(__dirname, '../../nv')));
  for (const f of await p.evaluate(() => window.__ev(`(() => { const L = Object.keys(BAU.lage).flatMap(n => [n, n + 's']); for (const n of ['1', '2']) L.push('boden' + n, 'bau' + n, 'boden' + n + 's', 'bau' + n + 's'); return L; })()`)))
    if (!da.has((/^b(oden|au)\d/.test(f) ? '' : 'l-') + f + '.webp')) mel('Bilder fehlen', f);
  await b.close(); S.zu();
  let rot = 0, ges = 0;
  for (const [a, L] of Object.entries(art).sort((x, y) => y[1].length - x[1].length)) {
    const schlimm = NIE.test(a) || L.length > JE_ART; ges += L.length; if (schlimm) rot++;
    console.log(`${schlimm ? '::error::' : '  '}${L.length} × ${a}: ${L.slice(0, 4).join(' | ')}`);
  }
  if (ges > GESAMT) { rot++; console.log(`::error::${ges} Funde auf ${n} Strecken, erlaubt sind ${GESAMT}`); }
  console.log(`${n} Strecken in ${Math.round((Date.now() - t0) / 1000)} s, ${ges} Funde, ${rot ? 'NICHT in Ordnung' : 'in Ordnung'}`);
  process.exit(rot ? 1 : 0);
})().catch(e => { console.log('::error::' + (e.stack || e)); process.exit(1); });
