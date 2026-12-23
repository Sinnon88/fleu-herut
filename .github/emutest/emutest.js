// Rundgang durch die echte Android-App im Emulator (als Gast). Fotos macht das simulierte Handy selbst.
const { _android } = require('playwright-core'); const { execSync } = require('child_process'); const fs = require('fs');
const PKG = 'shop.bosselstuuv.fleuherut', W = ms => new Promise(r => setTimeout(r, ms)); let bad = 0, nr = 0;
const ok = (t, x, d) => { if (!x) bad++; console.log(x ? 'ok   ' : 'FEHL ', t, d === undefined ? '' : JSON.stringify(d)); };
const foto = n => { try { fs.writeFileSync(`out/${String(++nr).padStart(2, '0')}-${n}.png`, execSync('adb exec-out screencap -p', { maxBuffer: 5e7 })); } catch (e) { console.log('Foto', n, e.message); } };
const oben = () => { const s = execSync('adb shell dumpsys activity activities', { maxBuffer: 5e7 }).toString(); return (s.match(/(?:topResumedActivity|mResumedActivity|ResumedActivity)[^\n]*/) || ['?'])[0].trim().slice(0, 160); };
(async () => {
  const [d] = await _android.devices(); console.log('Gerät', d.model(), 'Android', (await d.shell('getprop ro.build.version.release')).toString().trim());
  await d.shell(`am start -W -n ${PKG}/.MainActivity`); const wv = await d.webView({ pkg: PKG }, { timeout: 90000 }); const p = await wv.page();
  const errs = []; p.on('pageerror', e => errs.push(e.message)); p.on('console', m => m.type() === 'error' && console.log('Konsole', m.text().slice(0, 200)));
  const da = () => p.waitForFunction(() => window.__fleu && window.Capacitor, null, { timeout: 60000 });
  console.log('WebView', await p.evaluate(() => navigator.userAgent.match(/Chrome\/[\d.]+/)[0] + ' ' + document.readyState + ' ' + location.href));
  try { await da(); } catch (e) { foto('startet-nicht'); await p.reload(); await W(15000); console.log('nach Neuladen', await p.evaluate(() => [typeof window.__fleu, typeof window.Capacitor, document.body.innerText.slice(0, 300)]), errs); foto('neu-geladen'); throw e; }
  await W(5000); foto('start');
  const on = () => p.evaluate(() => [...document.querySelectorAll('.screen.on')].map(e => e.id).join());
  const klick = async (id, ms = 1200) => { await p.evaluate(i => document.getElementById(i).click(), id); await W(ms); };
  const info = await p.evaluate(() => ({ ver: FLEU_VER, app: Capacitor.isNativePlatform(), store: Capacitor.isPluginAvailable('FleuStore'), share: Capacitor.isPluginAvailable('FleuShare'), fenster: innerWidth + 'x' + innerHeight, ua: navigator.userAgent.match(/Chrome\/\d+/)[0] }));
  ok('App startet mit 18.34, Käufe und Teilen eingebaut', info.ver === 'v18.34' && info.app && info.store && info.share, info);
  ok('Server erreichbar (Shop von heute)', await p.evaluate(async () => { try { return !!(await Cloud.rpc('shop_heute', {})).tag; } catch (e) { return false; } }));
  await klick('bShop', 2500); foto('shop-angebote');
  for (const [i, n] of [[1, 'vereinsheim'], [2, 'kluntje-fleu-pass']]) { await p.evaluate(k => document.querySelectorAll('#shopTabs button')[k].click(), i); await W(2500); foto('shop-' + n); console.log('Shop', n, (await p.evaluate(() => document.querySelector('#scrShop').innerText.replace(/\s+/g, ' ').slice(0, 700)))); }
  ok('EDEKA-Kugel, Spur und Flagge vorhanden, NV-Sachen nicht', await p.evaluate(() => { const l = SHOP.filter(i => i.hs); const an = hsList().map(h => h.id); return an.includes('edeka-janssen') && !an.some(x => /nv/.test(x)) && l.filter(i => an.includes(i.hs)).length >= 3; }), await p.evaluate(() => SHOP.filter(i => i.hs).map(i => i.id + ':' + i.hs)));
  await p.evaluate(() => showTitle()); await W(800); await klick('bOnline'); await p.evaluate(() => { const n = document.getElementById('onName'); n.value = 'Emulator'; n.dispatchEvent(new Event('input', { bubbles: true })); }); 
  await p.evaluate(() => showTitle()); await W(800);
  // ganze Partie gegen den Computer
  await klick('bCpu', 900); await p.evaluate(() => { const c = document.querySelector("#chLen [data-v='500']"); if (c) c.click(); }); await W(400); await klick('lbyGo', 1200);
  await p.evaluate(() => { const r = document.getElementById('bRand'); if (r && r.offsetParent) r.click(); }); await W(500); await p.evaluate(() => { const r = document.getElementById('bGo'); if (r && r.offsetParent) r.click(); }); await W(4000); foto('partie-start');
  const fps = await p.evaluate(() => new Promise(r => { let n = 0; const t = performance.now(); const f = () => { n++; performance.now() - t < 4000 ? requestAnimationFrame(f) : r(Math.round(n / 4)); }; requestAnimationFrame(f); })); console.log('Bilder je Sekunde (Emulator ohne Grafikkarte, nur grob):', fps);
  const t0 = Date.now(); let wurf = 0, ph = '';
  while (Date.now() - t0 < 360000) { const r = await p.evaluate(() => { window.__speed = 6; const G = __fleu.G, t = G.teams[G.turn]; if (G.phase === 'aim' && t && t.human) { G.phase = 'cpu'; __fleu.cpuThrow(t); return 'w'; } return G.phase; }); if (r === 'w' && ++wurf === 3) foto('partie-mitte'); ph = r; if (r === 'end') break; await W(500); }
  await p.evaluate(() => { window.__speed = 1; }); await W(4000); foto('partie-ende');
  ok('Partie bis zum Ende gespielt', ph === 'end', { wuerfe: wurf, sek: Math.round((Date.now() - t0) / 1000), stand: await p.evaluate(() => __fleu.G.teams.map(t => t.throws)) });
  // Ergebnis-Bild: in die Galerie und ins Teilen-Menü
  await p.evaluate(() => document.getElementById('bSaveImg').click()); await W(5000); foto('bild-gespeichert');
  const sp = await p.evaluate(() => document.getElementById('bSaveImg').textContent), ls = execSync('adb shell "ls -lR /sdcard/Pictures 2>/dev/null"').toString(); ok('Ergebnis-Bild in der Galerie', /\.png/.test(ls), { knopf: sp, dateien: ls.split('\n').filter(x => /png/.test(x)) });
  try { const f = (ls.match(/\S.*\.png/) || [''])[0].split(/\s+/).pop(); const dir = (ls.match(/^(\/sdcard\/Pictures[^\n]*):\n[^]*?\.png/m) || [])[1]; const pfad = execSync('adb shell "find /sdcard/Pictures -name \'*.png\'"').toString().trim().split('\n')[0].trim(); execSync(`adb pull "${pfad}" out/ergebnis-bild.png`); } catch (e) { console.log('Bild holen', e.message.slice(0, 200)); }
  p.evaluate(() => document.getElementById('bCopy').click()).catch(() => {}); await W(5000); foto('teilen'); const o = oben(); ok('Teilen-Menü von Android öffnet sich', /Chooser|Resolver|intentresolver/i.test(o), o);
  await d.shell('input keyevent 4'); await W(2500); ok('Zurück in der App', new RegExp(PKG).test(oben()), oben());
  // In den Hintergrund und zurück, danach Kaltstart
  await d.shell('input keyevent 3'); await W(3000); await d.shell(`am start -n ${PKG}/.MainActivity`); await W(3000); foto('nach-hintergrund'); ok('Läuft nach dem Wechsel in den Hintergrund weiter', await p.evaluate(() => !!__fleu.G));
  ok('Keine Fehler im Spiel', !errs.length, errs);
  console.log(bad ? `${bad} Punkt(e) fehlgeschlagen` : 'ALLES OK'); await d.close(); process.exit(bad ? 1 : 0);
})().catch(e => { foto('abbruch'); console.log('ABBRUCH', e.stack.slice(0, 600)); process.exit(1); });
