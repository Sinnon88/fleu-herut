/* Fleu herut! – Service Worker: Spiel offline verfügbar, Updates kommen automatisch, wenn Internet da ist */
const CACHE = 'fleu-herut-202612300025';
const CORE = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png', './icon-maskable-512.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll([...CORE, './version.js'])).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k.startsWith('fleu-herut-') && k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const req = e.request; if (req.method !== 'GET') return;
  const url = new URL(req.url);
  const game = url.origin === location.origin && /\/(index\.html)?$/.test(url.pathname);
  if (game) {
    // Spiel selbst: erst Netz (neueste Version), sonst Kopie vom Handy – nur eine echte, vollständige Antwort ersetzt die Kopie. Abgelegte Fassungen (versionen/…) haben eine eigene Kopie
    const kopie = /\/versionen\//.test(url.pathname) ? url.pathname.replace(/index\.html$/, '') : './index.html', offline = async () => {
      const hit = await caches.match(kopie); if (hit || kopie === './index.html') return hit;
      const u = new URL(url.pathname.replace(/versionen\/.*$/, '') + url.search, url); u.searchParams.set('ersatz', '1'); return Response.redirect(u.href);   // noch keine Kopie: einmal die normale Fassung von der Hauptadresse (version.js)
    };
    e.respondWith(fetch(req).then(r => { if (r.ok && r.type === 'basic') { const cp = r.clone(); caches.open(CACHE).then(c => c.put(kopie, cp)); } return r.status >= 500 ? offline().then(hit => hit || r) : r; }).catch(offline));
    return;
  }
  if (req.mode === 'navigate') {
    // andere Seiten (Datenschutz, Impressum …): erst Netz, offline die Kopie oder das Spiel
    e.respondWith(fetch(req).then(r => { if (r.ok && r.type === 'basic') { const cp = r.clone(); caches.open(CACHE).then(c => c.put(req, cp)); } return r; }).catch(() => caches.match(req).then(hit => hit || caches.match('./index.html'))));
    return;
  }
  if (url.origin === location.origin || /fonts\.(googleapis|gstatic)\.com$/.test(url.hostname)) {
    // Bilder, Schrift: von der Kopie, im Hintergrund auffrischen
    e.respondWith(caches.match(req).then(hit => { const net = fetch(req).then(r => { if (r.ok || r.type === 'opaque') { const cp = r.clone(); caches.open(CACHE).then(c => c.put(req, cp)); } return r; }).catch(() => hit); return hit || net; }));
  }
});
