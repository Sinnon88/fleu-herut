/* Fleu herut! – Service Worker: Spiel offline verfügbar, Updates kommen automatisch, wenn Internet da ist */
const CACHE = 'fleu-herut-202612281140';
const CORE = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png', './icon-maskable-512.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(CORE)).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k.startsWith('fleu-herut-') && k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const req = e.request; if (req.method !== 'GET') return;
  const url = new URL(req.url);
  const game = url.origin === location.origin && /\/(index\.html)?$/.test(url.pathname);
  if (game) {
    // Spiel selbst: erst Netz (neueste Version), sonst Kopie vom Handy – nur eine echte, vollständige Antwort ersetzt die Kopie
    e.respondWith(fetch(req).then(r => { if (r.ok && r.type === 'basic') { const cp = r.clone(); caches.open(CACHE).then(c => c.put('./index.html', cp)); } return r.status >= 500 ? caches.match('./index.html').then(hit => hit || r) : r; }).catch(() => caches.match('./index.html')));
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
