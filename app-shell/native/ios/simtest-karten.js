// Karten, Gebäude und Hauptsponsoren zeigen und prüfen (nur Test, nie in der Store-App).
// Genutzt vom iPhone-Simulator (simtest.js) und von der Prüfung ohne Mac (.github/pruefung/).
// Greift direkt auf die Namen aus index.html zu (G, BAU, LTM, HAUPT …). Wird dort etwas umbenannt, muss es hier mit.
window.SimKarten = (function () {
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  let nvAlt = null;
  // Alle Hauptsponsoren zeigen, auch vorbereitete und noch nicht freigeschaltete (die Test-App bekommt niemand)
  function sponsorenAn() {
    if (!nvAlt) nvAlt = HAUPT.map(h => [h, h.aus, h.teile]);
    for (const h of HAUPT) { h.aus = false; h.teile = null; hsLaden(h); }
  }
  function sponsorenWieder() { if (nvAlt) for (const [h, aus, teile] of nvAlt) { h.aus = aus; h.teile = teile; } nvAlt = null; }
  // Feste Zufallsstrecke starten und anhalten: gleiche Nummer = gleiche Landschaft
  function start(seed, leg, wetter) {
    Object.assign(G, { datum: 1228, mode: 'cpu', weather: wetter, time: 11, wind: 'still', leg, zielM: 150, diff: 1 });
    const rs = randomSquad([]), W = a => a.map(i => WERFER[i]), T = { start: W(rs.start), bank: W(rs.bank), club: cpuClub(), weiser: [bwObj(BW_BUILTIN[0])] };
    newTeams(T, Object.assign({}, T, { club: cpuClub() }));
    startMatch(seed); if (typeof streckeJetzt === 'function') streckeJetzt(); G.paused = true;
    return G.course;
  }
  // Wo die Kamera hin soll: [x, y, Stelle an der Strecke, Breite des Ausschnitts in Metern] oder null
  function ort(name) {
    const c = G.course, i = Math.round(c.start + (c.wende - c.start) * 0.4), an = o => o && [o.x, o.y, Math.round(o.s), 75];
    if (name === 'markt') { const p = c.mk && c.mk.at(0, 55); return p && [p.x, p.y, c.mk.s, 150]; }
    if (name === 'turm') { const p = c.lt && c.lt.at(0, 55); return p && [p.x, p.y, c.lt.s, 190]; }
    if (name === 'hof') return an(c.deco.find(o => o.kind === 'farm'));
    if (name === 'haus') return an(c.deco.find(o => o.kind === 'house'));
    if (name === 'start') { const b = c.sp.banners[0]; return b && [c.xs[Math.round(b.s)], c.ys[Math.round(b.s)], Math.round(b.s), 60]; }
    return [c.xs[i], c.ys[i], i, 420];   // weit: Strecke von oben
  }
  // Bilder, die diese Strecke braucht und die (noch) fehlen
  function fehlend() {
    const c = G.course, kalt = c.weather === 'schnee' || c.weather === 'frost', L = [];
    for (const n of bauListe(c)) { if (!bauBild(n)) L.push('nv/l-' + n + (kalt && BAU.lage[n] ? '(s)' : '') + '.webp'); }
    if (c.lt) for (const n of [1, 2]) for (const a of ['boden', 'bau']) if (!ltmBild(a, n)) L.push('nv/' + a + n + '.webp');
    for (const h of hsList()) if (!h.img) L.push('Logo ' + h.name);
    return L;
  }
  // Ist auf dem Bild wirklich etwas zu sehen? Zahl verschiedener Farben in einem kleinen Abbild
  function farben() {
    const k = document.createElement('canvas'); k.width = 48; k.height = 48; const g = k.getContext('2d'); g.drawImage(document.getElementById('world'), 0, 0, 48, 48);
    const d = g.getImageData(0, 0, 48, 48).data, S = new Set(); for (let i = 0; i < d.length; i += 4) S.add((d[i] >> 4) + ',' + (d[i + 1] >> 4) + ',' + (d[i + 2] >> 4)); return S.size;
  }
  let jetzt = '';
  // „seed:Länge:Wetter:Ort“ zeigen. Antwort: { ms, mangel: [...] }, leere Liste = in Ordnung
  async function zeig(arg) {
    const [seed, leg, wetter, wo] = arg.split(':'), key = [seed, leg, wetter].join(':'), mangel = [], t0 = performance.now(); let bau = 0;
    sponsorenAn();
    if (jetzt !== key || !G.course || G.phase === 'title') { start(+seed, +leg, wetter); jetzt = key; bau = Math.round(performance.now() - t0); }
    const c = G.course;
    for (const h of hsList('gebaeude')) if (h.bau === 'markt' ? !c.mk : wo === 'turm' && !c.lt) mangel.push('Gebäude fehlt: ' + h.name);
    for (const f of ['bande', 'feld', 'anhaenger']) for (const h of hsList(f)) { const a = spArt(h, { bande: 'banner', feld: 'feld', anhaenger: 'plane' }[f]); if (!a || !a.width) mangel.push('Werbefläche leer: ' + h.name + ' ' + f); }
    if (!c.sp.banners.length) mangel.push('keine Banner an Start und Wende');
    const o = ort(wo); if (!o) mangel.push('Ort nicht auf der Strecke: ' + wo);
    else { Object.assign(G.cam, { x: o[0], y: o[1], a: 0, k: W / o[3] }); Object.assign(G.camT, G.cam); G.camHint = o[2]; }
    let f = fehlend(); for (let n = 0; n < 60 && f.length; n++) { await sleep(250); f = fehlend(); }
    if (f.length) mangel.push('nicht geladen: ' + f.slice(0, 6).join(', '));
    for (let n = 0; n < 60 && typeof VH !== 'undefined' && VH.an; n++) await sleep(250);   // erst wenn der Vorhang „Strecke wird geladen“ weg ist, gibt es ein Bild
    Object.assign(G.cam, o && { x: o[0], y: o[1], a: 0, k: W / o[3] }); Object.assign(G.camT, G.cam);
    await sleep(1500);   // Kacheln der Landschaft fertig zeichnen lassen
    draw(); const n = farben(); if (n < 12) mangel.push('Bild fast leer, nur ' + n + ' Farben');
    return { bau, ms: Math.round(performance.now() - t0), farben: n, mangel };
  }
  // Viele Spielstarts hintereinander mit dem Maler (zweiter Rechenkern): aus = Grund, wenn er dabei ausfällt, ms = Zeit bis das Bild steht
  async function maler(n) {
    const W = ['sonne', 'schnee', 'regen', 'nebel'], ms = []; sponsorenAn(); if (typeof MAL === 'undefined') return { aus: 'gibt es nicht', ms };
    for (let i = 0; i < n && !MAL.aus; i++) {
      start(27 + i, 1500, W[i % 4]); G.paused = false; const t0 = performance.now(); while (performance.now() - t0 < 15000 && !MAL.aus && (VH.an || !MAL.fertig || MAL.da !== MAL.nr)) await sleep(50);
      ms.push(Math.round(performance.now() - t0)); await sleep(700);
    }
    zu(); return { aus: MAL.aus ? MAL.grund || 'ja' : '', ms };
  }
  function zu() { sponsorenWieder(); jetzt = ''; G.paused = false; document.getElementById('bQuit').onclick(); }
  return { start, zeig, maler, zu, sponsorenAn, sponsorenWieder };
})();
