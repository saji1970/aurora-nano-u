// node shot.js <outdir> <png> <query>   (serves this folder, loads view.html, screenshots it)
const { chromium } = require('playwright'); const http = require('http'); const fs = require('fs'); const path = require('path');
const [, , outdir, png, query] = process.argv; const here = __dirname;
const types = { '.html': 'text/html', '.js': 'text/javascript', '.stl': 'application/octet-stream' };
const srv = http.createServer((req, res) => { let p = decodeURIComponent(req.url.split('?')[0]);
  let f = p.startsWith('/out/') ? path.join(path.resolve(outdir), p.slice(5)) : path.join(here, p);
  fs.readFile(f, (e, d) => { if (e) { res.writeHead(404); res.end(); return; } res.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); res.end(d); }); });
srv.listen(0, async () => { const port = srv.address().port; const q = new URLSearchParams(query); const w = +q.get('w') || 1800, h = +q.get('h') || 1100;
  const b = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const pg = await b.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: +q.get('dpr') || 1 });
  pg.on('console', m => console.log('page:', m.text())); pg.on('pageerror', e => console.log('err:', e.message));
  await pg.goto(`http://localhost:${port}/${q.get('page') || 'view.html'}?dir=out&${query}`); await pg.waitForFunction(() => window.DONE, null, { timeout: 120000 });
  await pg.screenshot({ path: png }); await b.close(); srv.close(); });
