const { execSync } = require('child_process'), fs = require('fs'), teil = process.argv[2]; let F = 0;
const C = (t, x, d) => { if (!x) F = 1; console.log(x ? 'ok  ' : 'FEHL', teil, t, x && d === undefined ? '' : JSON.stringify(d)); }, w = ms => new Promise(r => setTimeout(r, ms));
(async () => {
  let ziel; for (let i = 0; i < 20 && !ziel; i++) { try { ziel = (await (await fetch('http://127.0.0.1:9222/json')).json()).find(t => t.type === 'page'); } catch (e) { } if (!ziel) await w(1500); }
  if (!ziel) { console.log('FEHL keine Verbindung zur App'); process.exit(1); }
  const s = new WebSocket(ziel.webSocketDebuggerUrl); await new Promise((r, j) => { s.onopen = r; s.onerror = j; }); let n = 0; const wart = {}, err = []; s.onclose = () => { console.log('FEHL', teil, 'Verbindung zur Webansicht weg'); process.exit(1); };
  s.onmessage = e => { const m = JSON.parse(e.data); if (m.id && wart[m.id]) { wart[m.id](m); delete wart[m.id]; } if (m.method === 'Runtime.exceptionThrown') err.push((m.params.exceptionDetails.exception || {}).description || m.params.exceptionDetails.text); };
  const send = (method, params = {}) => new Promise(r => { const id = ++n; wart[id] = r; s.send(JSON.stringify({ id, method, params })); });
  await send('Runtime.enable');
  const roh = async x => { const r = await send('Runtime.evaluate', { expression: x, awaitPromise: true, returnByValue: true }); if (r.result.exceptionDetails) throw new Error(((r.result.exceptionDetails.exception || {}).description || 'Fehler').slice(0, 300)); return r.result.result.value; };
  const ev = x => roh(`window.__ev(${JSON.stringify(x)})`), klick = q => roh(`(()=>{const e=document.querySelector(${JSON.stringify(q)});if(e)e.click();return !!e})()`);
  const foto = t => { try { fs.writeFileSync(`out/${teil}-${t}.png`, execSync('adb exec-out screencap -p', { maxBuffer: 5e7 })); } catch (e) { } };
  const bis = async (x, ms = 40000) => { const t = Date.now(); while (Date.now() - t < ms) { if (await ev(x)) return true; await w(400); } return false; };
  C('Fassung', true, await roh('window.FLEU_VER')); C('Webansicht', true, (await roh('navigator.userAgent')).match(/Chrome\/[\d.]+/)[0]);
  if (teil !== '2') { C('Hauptmenü', await bis('G.phase==="title"'), await ev('G.phase')); await w(3000); foto('menue'); }
  if (teil === '1') {
    for (const [q, z] of [['openAcct()', 'konto'], [null, 'laden', '#bShop'], [null, 'einstellungen', '#bSettings']].map(x => [x[2] || x[0], x[1]])) { if (q[0] === '#') C(z, await klick(q)); else await ev(q); await w(2500); foto(z); }
    await roh('location.reload()').catch(() => 0); await w(9000);
  }
  if (teil !== '2') {
    for (const wetter of teil === '1' ? ['sonne', 'regen', 'schnee'] : ['nebel']) {
      await bis('G.phase==="title"'); const t0 = Date.now();
      await klick('#bCpu'); await w(900); C('Wetter wählbar ' + wetter, await klick(`.chip[data-v=${wetter}]`)); await w(900); for (const q of ['#lbyGo', '#bRand', '#bGo']) { await klick(q); await w(900); }
      C('Partie beginnt ' + wetter, await bis('["aim","intro"].includes(G.phase)&&!!G.course'), [await ev('G.phase'), Date.now() - t0]);
      let wuerfe = 0; const t = Date.now(); while (Date.now() - t < 75000 && wuerfe < 4) { if (await ev('G.phase==="aim"&&!G.throwAnim&&G.turn===0&&!!G.aim')) { const v = await ev('G.teams[0].throws'); await ev('G.aim.pow=.8,G.aim.set=true,throwNow()').catch(e => C('Wurf', false, e.message)); await bis(`G.teams[0].throws>${v}`, 15000); wuerfe++; } await w(500); }
      const st = await ev('JSON.stringify([G.phase,G.weather,G.teams.map(t=>[t.throws,Math.round(t.ball.s)])])'); C('Würfe ' + wetter, wuerfe >= 2 && JSON.parse(st)[2][1][0] >= 1, st); foto('partie-' + wetter);
      const L = JSON.parse(await roh(`(()=>{const h=document.querySelector('#hud').getBoundingClientRect(),c=document.querySelector('#world'),r=c.getBoundingClientRect();return JSON.stringify([innerWidth,innerHeight,h.width,h.height,r.width,r.height,c.width,c.height].map(Math.round))})()`)); C('Spielfeld füllt den Bildschirm', L[2] === L[0] && L[3] === L[1] && L[4] === L[0] && L[5] === L[1] && L[6] >= L[0] && L[7] >= L[1], L);
      const fps = await roh('new Promise(r=>{let n=0,t=performance.now();const f=()=>{n++;performance.now()-t<3000?requestAnimationFrame(f):r(Math.round(n/3))};f()})'); C('Bilder je Sekunde (Emulator, nur grob)', fps > 1, fps);
      if (teil === '1' && wetter === 'schnee') break; await roh('location.reload()').catch(() => 0); await w(9000);
    }
  } else { await w(2000); C('nach dem Zurückholen läuft die Partie weiter', await ev('!!G.course&&G.phase!=="title"'), await ev('G.phase')); foto('zurueck'); const v = await ev('G.phase'); C('Zeichnet weiter', await roh('new Promise(r=>{let n=0;const f=()=>++n>5?r(true):requestAnimationFrame(f);f();setTimeout(()=>r(false),8000)})'), v); }
  C('keine Fehler', !err.length, err.slice(0, 5)); process.exit(F);
})().catch(e => { console.log('ABBRUCH', e.message); process.exit(1); });
