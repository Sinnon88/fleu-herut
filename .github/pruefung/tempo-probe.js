// Schlägt die Tempo-Messung wirklich an? Setzt in eine Fassung absichtlich Fehler und verlangt, dass jeder gefunden wird. Dazu alt gegen alt: da darf nichts rot sein.
//   node tempo-probe.js FASSUNG [name,name]
const { spawnSync } = require('child_process'), fs = require('fs'), path = require('path'), os = require('os');
const [, , V, NUR] = process.argv, warte = 'const __w = ms => { const t = performance.now(); while (performance.now() - t < ms); };';
const PROBEN = {
  gleich: ['wurf', '', null],
  langsam: ['wurf', warte + '{ const d = draw; draw = () => { d(); __w(4); }; }', /Arbeit je Bild/],
  haenger: ['wurf', warte + '{ const d = draw; let n = 0; draw = () => { d(); if (G.throwAnim && ++n % 25 === 0) __w(60); }; }', /Hänger je/],
  malen: ['wurf', '{ const d = draw; draw = () => { d(); ctx.save(); ctx.globalAlpha = .01; for (let i = 0; i < 3; i++) ctx.fillRect(0, 0, W, H); ctx.restore(); }; }', /gemalte Punkte/],
  kacheln: ['weit', '{ const d = draw; draw = () => { d(); if (G.throwAnim) bodenKachel(G.course, G.cam, 0, 0); }; }', /Bodenkacheln/],
  finger: ['wurf', 'cv.addEventListener("pointermove", e => { if (performance.now() > 15000) e.stopImmediatePropagation(); }, true);', /Finger ohne Wirkung|Finger geht nicht|zu wenig gespielt/],
  zeichnen: ['wurf', '{ const d = draw; draw = () => { d(); if (G.throwAnim) null.x; }; }', /^Fehler$/],
  stocken: ['wurf', 'setInterval(() => { if (G.teams.length) __w(400); }, 9000);' + warte, /Aussetzer|Stillstand/],
  einfrieren: ['wurf', 'setTimeout(() => { window.requestAnimationFrame = () => 0; }, 45000);', /Bild steht|Stillstand|zu wenig gespielt/],
  speichern: ['online', 'setInterval(() => { if (Net.live) localStorage.setItem("probe", "x".repeat(20000)); }, 400);', /geschrieben|Speichern/],
  fehler: ['wurf', 'setInterval(() => { if (G.teams.length) null.x; }, 4000);', /^Fehler$/],
  leck: ['wurf', '{ const d = draw, L = []; draw = () => { d(); L.push(new Array(9000).fill(1.5)); }; }', /Speicher mehr/],
  abfragen: ['wurf', 'setInterval(() => { fetch(SUPA.url + "/rest/v1/rpc/probe").catch(() => {}); }, 3000);', /Server-Abfragen/],
  nachrichten: ['online', 'setInterval(() => { if (Net.live) Net.ping(); }, 400);', /Online-Nachrichten/],
};
let schlecht = 0;
for (const [name, [szene, stoer, soll]] of Object.entries(PROBEN)) {
  if (NUR && !NUR.split(',').includes(name)) continue;
  const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'probe-')), r = spawnSync(process.execPath, [path.join(__dirname, 'tempo.js'), V, V, szene, soll ? '1' : '2'], { env: { ...process.env, OUT, STOER: stoer, SEK: process.env.SEK || '50', GITHUB_STEP_SUMMARY: '' }, encoding: 'utf8' });
  let j = null; try { j = JSON.parse(fs.readFileSync(path.join(OUT, szene + '.json'), 'utf8')); } catch (e) { /* unten */ }
  const rot = j ? [...j.Z.filter(z => z.u === 'rot').map(z => z.k), ...(/NICHT MESSBAR/.test(j.kopf) ? [j.kopf] : [])] : ['kein Ergebnis: ' + (r.stderr || r.stdout).slice(-300)], gut = soll ? rot.some(k => soll.test(k)) : !!j && !rot.length;
  if (!gut) schlecht++; console.log(`${gut ? 'ok  ' : 'FEHL'} ${name}: rot bei ${rot.join(', ') || 'nichts'}`); if (!gut) console.log(`::error::Probe „${name}“ ${soll ? 'wurde nicht erkannt' : 'gibt Fehlalarm'}`);
}
process.exit(schlecht ? 1 : 0);
