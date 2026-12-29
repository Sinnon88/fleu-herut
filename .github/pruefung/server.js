// Kleiner Webserver für die Prüfung ohne Mac: liefert app-shell/www wie in der App aus, dazu simstep.txt aus dem Speicher
const http = require('http'), fs = require('fs'), path = require('path');
const WWW = path.join(__dirname, '../../app-shell/www');
const ART = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.webp': 'image/webp', '.png': 'image/png', '.ogg': 'audio/ogg', '.mp3': 'audio/mpeg', '.webmanifest': 'application/json' };
module.exports = () => new Promise(fertig => {
  const S = { schritt: '0 noop' };
  const srv = http.createServer((q, r) => {
    const n = path.normalize(decodeURIComponent(q.url.split('?')[0])); if (n === '/simstep.txt') { r.writeHead(200, { 'content-type': 'text/plain' }); return r.end(S.schritt); }
    const f = path.join(WWW, n === '/' ? 'index.html' : n);
    if (!f.startsWith(WWW + path.sep) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'content-type': ART[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  }).listen(0, '127.0.0.1', () => { S.url = `http://localhost:${srv.address().port}/`; S.zu = () => srv.close(); fertig(S); });
});
