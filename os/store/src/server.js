// Aurora Store HTTP server.
//   npm start                      -> http://localhost:8787
//   STORE_DATA=./data PORT=8787 STORE_ADMIN_TOKEN=... npm start
//
// Device API (glasses + companion app):  GET /v1/catalog, /v1/search?q=, /v1/apps/:id, /v1/apps/:id/manifest,
//                                        /v1/apps/:id/download, POST /v1/apps/:id/rating
// Developer API (Bearer <api key>):      POST /v1/dev/register, GET /v1/dev/me, POST /v1/dev/submissions
// Review API (Bearer <admin token>):     GET /v1/review/queue, POST /v1/review/submissions/:id
import { createServer } from 'node:http';
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname, extname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { Store, StoreError } from './store.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const PUBLIC = join(HERE, '..', 'public');
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.svg': 'image/svg+xml' };

export function createStoreServer({ dataDir = process.env.STORE_DATA ?? join(HERE, '..', 'data'), adminToken = process.env.STORE_ADMIN_TOKEN } = {}) {
  const store = new Store(dataDir);
  const admin = adminToken || randomBytes(18).toString('base64url');

  const server = createServer(async (req, res) => {
    const url = new URL(req.url, 'http://x');
    const path = url.pathname;
    const send = (code, body, type = 'application/json') => {
      const b = Buffer.isBuffer(body) ? body : Buffer.from(type === 'application/json' ? JSON.stringify(body) : body);
      res.writeHead(code, { 'Content-Type': type, 'Content-Length': b.length, 'Cache-Control': 'no-store' });
      res.end(b);
    };
    const bearer = (req.headers.authorization ?? '').replace(/^Bearer\s+/i, '');
    const readBody = (limit) => new Promise((ok, fail) => {
      const chunks = []; let n = 0;
      req.on('data', (c) => { n += c.length; if (n > limit) { fail(new StoreError(413, 'body too large')); req.destroy(); } else chunks.push(c); });
      req.on('end', () => ok(Buffer.concat(chunks))); req.on('error', fail);
    });
    const json = async () => { const b = await readBody(64 * 1024); try { return JSON.parse(b.toString() || '{}'); } catch { throw new StoreError(400, 'body must be JSON'); } };
    const dev = () => { const d = store.developerByKey(bearer); if (!d) throw new StoreError(401, 'missing or unknown developer API key'); return d; };
    const isAdmin = () => {
      const a = Buffer.from(bearer), b = Buffer.from(admin);
      if (a.length !== b.length || !timingSafeEqual(a, b)) throw new StoreError(401, 'reviewer token required');
    };

    try {
      let m;
      // ---- device API
      if (req.method === 'GET' && path === '/v1/catalog') return send(200, store.catalog(url.searchParams.get('category')));
      if (req.method === 'GET' && path === '/v1/search') return send(200, store.search(url.searchParams.get('q') ?? '', url.searchParams.get('limit')));
      if ((m = path.match(/^\/v1\/apps\/([\w.]+)(\/manifest|\/download|\/rating)?$/))) {
        const [, id, sub] = m;
        if (req.method === 'POST' && sub === '/rating') { store.rate(id, (await json()).stars); return send(200, { ok: true }); }
        if (req.method !== 'GET') throw new StoreError(405, 'method not allowed');
        const app = store.app(id);
        if (!app) throw new StoreError(404, `no published app ${id}`);
        if (!sub) return send(200, store.listing(app));
        if (sub === '/manifest') return send(200, app.manifest);
        const d = store.download(id);
        res.setHeader('Content-Disposition', `attachment; filename="${d.name}"`);
        return send(200, d.bytes, 'application/vnd.android.package-archive');
      }
      // ---- developer API
      if (req.method === 'POST' && path === '/v1/dev/register') { const b = await json(); return send(201, store.registerDeveloper(b.name, b.email)); }
      if (req.method === 'GET' && path === '/v1/dev/me') { const d = dev(); return send(200, { developer: d, ...store.developerOverview(d.id) }); }
      if (req.method === 'POST' && path === '/v1/dev/submissions') {
        const d = dev();
        const apk = await readBody(200 * 1024 * 1024 + 1);
        const p = url.searchParams;
        const r = store.submit(d.id, apk, { versionCode: p.get('versionCode'), summary: p.get('summary'), category: p.get('category') ?? undefined });
        return send(r.status === 'rejected' ? 422 : 201, r);
      }
      // ---- review API
      if (req.method === 'GET' && path === '/v1/review/queue') { isAdmin(); return send(200, store.reviewQueue()); }
      if (req.method === 'POST' && (m = path.match(/^\/v1\/review\/submissions\/(\d+)$/))) {
        isAdmin(); const b = await json(); return send(200, store.decide(Number(m[1]), b.decision, b.note ?? ''));
      }
      // ---- web pages
      if (req.method === 'GET') {
        const file = path === '/' ? 'index.html' : path.slice(1);
        const full = join(PUBLIC, file);
        if (!file.includes('..') && existsSync(full)) return send(200, readFileSync(full), TYPES[extname(full)] ?? 'application/octet-stream');
      }
      throw new StoreError(404, 'not found');
    } catch (e) {
      if (e instanceof StoreError) return send(e.status, { error: e.message });
      console.error(e);
      return send(500, { error: 'internal error' });
    }
  });
  return { server, store, adminToken: admin };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT ?? 8787);
  const { server, adminToken } = createStoreServer();
  server.listen(port, () => {
    console.log(`Aurora Store on http://localhost:${port}`);
    console.log(`  developer console: http://localhost:${port}/developer.html`);
    console.log(`  review console:    http://localhost:${port}/review.html`);
    if (!process.env.STORE_ADMIN_TOKEN) console.log(`  reviewer token (set STORE_ADMIN_TOKEN to fix it): ${adminToken}`);
  });
}
