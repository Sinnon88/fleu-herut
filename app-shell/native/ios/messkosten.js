// Was kostet ein Zeichenbefehl in Safari? Läuft im Spiel nach dem Start, braucht window.__ev. Ergebnis: Text, Millisekunden je Aufruf, Malen mit getImageData erzwungen.
window.__kosten = async () => {
  const ev = window.__ev, R = [], W = document.getElementById('world'), warte = ms => new Promise(r => setTimeout(r, ms));
  const probe = document.createElement('canvas'); probe.width = probe.height = 1; const pg = probe.getContext('2d', { willReadFrequently: true });
  const fertig = cv => { pg.drawImage(cv, 0, 0, 1, 1); pg.getImageData(0, 0, 1, 1); };      // wartet, bis cv wirklich gemalt ist, ohne cv selbst umzustellen
  const mess = async (name, n, f, cv) => { try { f(0); fertig(cv()); const t = performance.now(); for (let i = 1; i <= n; i++) f(i); fertig(cv()); R.push([name, (performance.now() - t) / n]); } catch (e) { R.push([name + ' FEHLER ' + e.message, 0]); } await warte(5); };
  const z = document.createElement('canvas'); z.width = W.width; z.height = W.height; const g = z.getContext('2d'), w = z.width, h = z.height, Z = () => z;
  await mess('leer', 20, () => g.fillRect(0, 0, 1, 1), Z);
  await mess('fläche', 10, () => { g.fillStyle = '#6a5'; g.fillRect(0, 0, w, h); }, Z);
  for (const nm of ['wiese', 'teer', 'pflug']) for (const q of [0, 2, 4]) await mess(`muster ${nm} ${q ? 'klein' + q : 'voll'} gedreht`, 4, i => { ev(`window.__p=(TEXPPM=0,${q}?(texKlein('${nm}',${q})):PAT['${nm}'])`); const p = window.__p; if (!p) throw Error('kein Muster'); p.setTransform(new DOMMatrix().rotate(17).scale(1.3)); g.fillStyle = p; g.fillRect(0, 0, w, h); }, Z);
  await mess('macro weiches Licht', 4, () => { g.save(); g.globalCompositeOperation = 'soft-light'; g.globalAlpha = .4; g.fillStyle = ev("PAT.macro"); g.fillRect(0, 0, w, h); g.restore(); }, Z);
  await mess('wetterBild groß gezogen', 6, () => g.drawImage(ev("wetterBild(G.course.weather,true)"), 0, 0, w, h), Z);
  const s = []; for (let i = 0; i < 12; i++) { const q = document.createElement('canvas'); q.width = q.height = 512; const c = q.getContext('2d'); c.fillStyle = '#48' + (i % 10); c.fillRect(0, 0, 512, 512); s.push(q); fertig(q); }
  await mess('12 Bodenkacheln 512', 6, () => s.forEach((q, i) => g.drawImage(q, i % 3 * 512, (i >> 2) * 512)), Z);
  await mess('12 Kacheln mit Schrumpfen', 6, () => s.forEach((q, i) => g.drawImage(q, i % 3 * 300, (i >> 2) * 300, 301, 301)), Z);
  const bi = [...ev("typeof BAU==='undefined'?[]:BAU.cv")].filter(e => e[1].cv && e[1].cv.width); bi.sort((a, b) => b[1].cv.width * b[1].cv.height - a[1].cv.width * a[1].cv.height);
  for (const [n, e] of bi.slice(0, 6)) { const c = e.cv; await mess(`ausschnitt aus ${n} ${c.width}x${c.height}`, 10, i => g.drawImage(c, c.width / 2, c.height / 2, 100, 100, 50, 50, 100, 100), Z); await mess(`ganz ${n} gedreht`, 4, () => { g.save(); g.translate(300, 300); g.rotate(.4); g.drawImage(c, -200, -200, 400, 400); g.restore(); }, Z); }
  await mess('1000 kurze Striche', 3, () => { for (let i = 0; i < 1000; i++) { g.strokeStyle = i & 1 ? '#567638' : '#64863f'; g.globalAlpha = .5 + (i % 50) / 100; g.lineWidth = 1.3; g.beginPath(); g.moveTo(i % 700, 50); g.quadraticCurveTo(i % 700 + 5, 55, i % 700 + 9, 70); g.stroke(); } g.globalAlpha = 1; }, Z);
  await mess('200 kleine Bilder je Lage', 3, () => { const q = s[0]; for (let i = 0; i < 200; i++) { g.setTransform(.9, .3, -.3, .9, i * 3, i * 2); g.drawImage(q, i, 0, 200, 60, 0, 0, 100, 30); } g.setTransform(1, 0, 0, 1, 0, 0); }, Z);
  // Aufbau der Strecke in Einzelteilen
  for (const a of ['graben', 'rain', 'zaun', 'hecke', 'kante']) await mess('Aufbau streif ' + a, 1, () => { ev(`BAU.cv.delete('st${a}'+G.course.weather)`); window.__q = ev(`streifBild('${a}')`); }, () => window.__q.cv);
  await mess('Aufbau Gartenhecke', 1, () => { ev("BAU.cv.delete('hecke'+G.course.weather)"); window.__q = ev('heckeBild()'); }, () => window.__q);
  for (const [n] of bi.slice(0, 14)) if (!/^st|^hecke/.test(n)) await mess('Aufbau bild ' + n, 1, () => { ev(`BAU.cv.delete('${n}')`); window.__q = ev(`bauBild('${n}')`); fertig(window.__q.lo); }, () => window.__q.cv);
  await mess('Aufbau Marktplatz', 1, () => { window.__q = ev('G.course.mk?mktSprite(G.course):{cv:cv}'); }, () => window.__q.cv);
  await mess('Aufbau Texturen (ART)', 1, () => { ev("artKey='';makePatterns()"); }, () => ev('G.art.tex.wiese'));
  await mess('eine Bodenkachel', 4, i => { window.__q = ev(`TEXPPM=G.cam.k*DPR,bodenKachel(G.course,G.cam,Math.round(bodenSicht(G.cam).u/512)+${i % 2},Math.round(bodenSicht(G.cam).v/512))`); }, () => window.__q.cv);
  await mess('eine Landschaftskachel grob', 4, i => { window.__q = {}; ev(`{const b=LAND.BK[0],q=LAND.basis[${i}%LAND.basis.length],it=landTileGen(G.course,b,q[1],q[2],__q,true);TEXPPM=b.ppm;while(!it.next().done);TEXPPM=0}`); }, () => window.__q.cv);
  ev('TEXPPM=0');
  for (const [n, a] of [['nah', 'G.cam.k'], ['nah ohne Bodenbild', 'G.cam.k'], ['weit', '1.2']]) { ev(`window.__k0=G.cam.k;window.__bz=bodenZeigen;if(${n === 'nah ohne Bodenbild'})bodenZeigen=()=>false`); await mess('ganzes Bild ' + n, 8, () => { ev(`G.cam.k=${a};draw()`); }, () => W); ev('G.cam.k=__k0;bodenZeigen=__bz'); }
  return R.map(([n, v]) => n + ': ' + v.toFixed(2)).join('\n');
};
