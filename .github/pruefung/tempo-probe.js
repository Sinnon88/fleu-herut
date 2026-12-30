// Schlägt die Tempo-Messung wirklich an? Setzt in eine Fassung absichtlich Fehler und verlangt, dass jeder gefunden wird. Dazu alt gegen alt: da darf nichts rot sein.
//   node tempo-probe.js FASSUNG [name,name]
const { spawnSync } = require('child_process'), fs = require('fs'), path = require('path'), os = require('os');
const [, , V, NUR] = process.argv, warte = 'const __w = ms => { const t = performance.now(); while (performance.now() - t < ms); };';
const PROBEN = {
  gleich: ['wurf', '', null],
  langsam: ['wurf', warte + '{ const d = draw; draw = () => { d(); __w(4); }; }', /Arbeit je Bild/],
  haenger: ['wurf', warte + '{ const d = draw; let n = 0; draw = () => { d(); if (G.throwAnim && ++n % 25 === 0) __w(60); }; }', /Hänger je/],
  malen: ['wurf', '{ const d = draw; draw = () => { d(); ctx.save(); ctx.globalAlpha = .01; for (let i = 0; i < 3; i++) ctx.fillRect(0, 0, W, H); ctx.restore(); }; }', /gemalte Punkte/],
  finger: ['wurf', 'setInterval(() => { if (G.teams.length && G.phase === "aim") ptrs.set(99, { x: 5, y: 5 }); cv.addEventListener("pointerdown", () => ptrs.set(99, { x: 5, y: 5 }), true); }, 3000);', /Finger ohne Wirkung|Finger geht nicht/],
  fehler: ['wurf', 'setInterval(() => { if (G.teams.length) null.x; }, 4000);', /^Fehler$/],
  leck: ['wurf', '{ const d = draw, L = []; draw = () => { d(); L.push(new Array(9000).fill(1.5)); }; }', /Speicher mehr/],
  nachrichten: ['online', 'setInterval(() => { if (Net.live) Net.ping(); }, 400);', /Online-Nachrichten/],
};
let schlecht = 0;
for (const [name, [szene, stoer, soll]] of Object.entries(PROBEN)) {
  if (NUR && !NUR.split(',').includes(name)) continue;
  const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'probe-')), r = spawnSync(process.execPath, [path.join(__dirname, 'tempo.js'), V, V, szene, soll ? '1' : '2'], { env: { ...process.env, OUT, STOER: stoer, SEK: process.env.SEK || '35', GITHUB_STEP_SUMMARY: '' }, encoding: 'utf8' });
  let j = null; try { j = JSON.parse(fs.readFileSync(path.join(OUT, szene + '.json'), 'utf8')); } catch (e) { /* unten */ }
  const rot = j ? [...j.Z.filter(z => z.u === 'rot').map(z => z.k), ...(/NICHT MESSBAR/.test(j.kopf) ? [j.kopf] : [])] : ['kein Ergebnis: ' + (r.stderr || r.stdout).slice(-300)], gut = soll ? rot.some(k => soll.test(k)) : !!j && !rot.length;
  if (!gut) schlecht++; console.log(`${gut ? 'ok  ' : 'FEHL'} ${name}: rot bei ${rot.join(', ') || 'nichts'}`); if (!gut) console.log(`::error::Probe „${name}“ ${soll ? 'wurde nicht erkannt' : 'gibt Fehlalarm'}`);
}
process.exit(schlecht ? 1 : 0);
