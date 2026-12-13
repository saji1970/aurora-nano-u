import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createStoreServer } from '../src/server.js';
import { makeZip, axmlStrings, readEntry } from '../src/zip.js';
import { validateManifest, autoReview } from '../src/manifest.js';
import { seed } from '../scripts/seed.js';

const lingua = JSON.parse(readFileSync(new URL('../seed/com.lingua.translate.json', import.meta.url)));

/** A compiled-manifest stand-in: an AXML chunk whose UTF-16 string pool holds the given strings. */
function fakeAxml(strings) {
  const data = Buffer.concat(strings.map((s) => { const b = Buffer.alloc(2 + s.length * 2 + 2); b.writeUInt16LE(s.length, 0); b.write(s, 2, 'utf16le'); return b; }));
  const offsets = Buffer.alloc(strings.length * 4); let o = 0;
  strings.forEach((s, i) => { offsets.writeUInt32LE(o, i * 4); o += 2 + s.length * 2 + 2; });
  const pool = Buffer.alloc(28);
  pool.writeUInt16LE(0x0001, 0); pool.writeUInt16LE(28, 2); pool.writeUInt32LE(28 + offsets.length + data.length, 4);
  pool.writeUInt32LE(strings.length, 8); pool.writeUInt32LE(0, 16); pool.writeUInt32LE(28 + offsets.length, 20);
  const head = Buffer.alloc(8); head.writeUInt16LE(0x0003, 0); head.writeUInt16LE(8, 2);
  return Buffer.concat([head, pool, offsets, data]);
}
const apk = (manifest, pkg = manifest.appId) => makeZip({
  'AndroidManifest.xml': fakeAxml(['versionCode', 'package', pkg, 'android.intent.action.MAIN']),
  'assets/aurora-capabilities.json': JSON.stringify(manifest),
  'classes.dex': Buffer.alloc(100),
});

test('zip round trip and AXML package check', () => {
  const z = apk(lingua);
  assert.equal(JSON.parse(readEntry(z, 'assets/aurora-capabilities.json')).appId, 'com.lingua.translate');
  assert.ok(axmlStrings(readEntry(z, 'AndroidManifest.xml')).includes('com.lingua.translate'));
});

test('manifest validation matches the agent runtime rules', () => {
  assert.deepEqual(validateManifest(lingua), []);
  const bad = { appId: 'nodot', appName: 'X', capabilities: [{ id: 'other.x', title: 'X', description: 'tiny', examples: ['do {it}'] }] };
  const p = validateManifest(bad).join('\n');
  assert.match(p, /not a valid Android package/); assert.match(p, /must start with/); assert.match(p, /real description/); assert.match(p, /unknown slot \{it\}/);
});

test('automated review blocks face recognition and flags undisclosed camera use', () => {
  const face = { ...lingua, capabilities: [{ ...lingua.capabilities[0], description: 'Uses facial recognition to identify people you meet.' }] };
  assert.ok(autoReview(face, { apkStrings: [lingua.appId] }).some((f) => f.level === 'block' && /face/.test(f.text)));
  const noDisclosure = { ...lingua, disclosures: [] };
  assert.ok(autoReview(noDisclosure, { apkStrings: [lingua.appId] }).some((f) => f.level === 'review' && /camera/.test(f.text)));
  const sneaky = { appId: 'com.a.b', appName: 'B', capabilities: [{ id: 'com.a.b.pay', title: 'Pay the bill', description: 'Pays the restaurant bill with your card.' }] };
  assert.ok(autoReview(sneaky, { apkStrings: ['com.a.b'] }).some((f) => /not marked sensitive/.test(f.text)));
});

test('developer submits, reviewer approves, glasses find it by capability and download it', async (t) => {
  const { server } = createStoreServer({ dataDir: mkdtempSync(join(tmpdir(), 'store-')), adminToken: 'review-secret' });
  await new Promise((r) => server.listen(0, r));
  t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}`;
  const j = async (path, opts = {}) => { const r = await fetch(base + path, opts); return { status: r.status, body: await r.json() }; };

  const reg = await j('/v1/dev/register', { method: 'POST', body: JSON.stringify({ name: 'Lingua Labs', email: 'dev@lingua.example' }) });
  assert.equal(reg.status, 201);
  const auth = { Authorization: `Bearer ${reg.body.apiKey}` };

  // Package name in the APK doesn't match: rejected automatically.
  const wrong = await j('/v1/dev/submissions?versionCode=1&summary=x', { method: 'POST', headers: auth, body: apk(lingua, 'com.someone.else') });
  assert.equal(wrong.status, 422);
  assert.equal(wrong.body.status, 'rejected');

  const sub = await j('/v1/dev/submissions?versionCode=21&summary=Translate%20signs&category=Travel', { method: 'POST', headers: auth, body: apk(lingua) });
  assert.equal(sub.status, 201);
  assert.equal(sub.body.status, 'in_review');

  // Not visible until reviewed; the queue needs the reviewer token.
  assert.equal((await j('/v1/search?q=translate')).body.length, 0);
  assert.equal((await j('/v1/review/queue', { headers: auth })).status, 401);
  const rev = { Authorization: 'Bearer review-secret' };
  const queue = await j('/v1/review/queue', { headers: rev });
  assert.equal(queue.body.length, 1);
  assert.equal((await j(`/v1/review/submissions/${sub.body.id}`, { method: 'POST', headers: rev, body: JSON.stringify({ decision: 'approve' }) })).body.status, 'published');

  const hits = (await j('/v1/search?q=' + encodeURIComponent('what does this menu say, translate it'))).body;
  assert.equal(hits[0].appId, 'com.lingua.translate');
  assert.ok(hits[0].capabilities.includes('Translate a sign or menu'));
  assert.equal((await j('/v1/apps/com.lingua.translate/manifest')).body.capabilities.length, 3);
  const dl = await fetch(base + hits[0].downloadUrl);
  const bytes = Buffer.from(await dl.arrayBuffer());
  const { createHash } = await import('node:crypto');
  assert.equal(createHash('sha256').update(bytes).digest('hex'), hits[0].sha256);
  assert.equal((await j('/v1/apps/com.lingua.translate')).body.installs, 1);

  // Updates must raise the version code; another developer can't take the app id.
  const same = await j('/v1/dev/submissions?versionCode=21&summary=x', { method: 'POST', headers: auth, body: apk(lingua) });
  assert.match(same.body.findings.map((f) => f.text).join(), /versionCode must be above 21/);
  const other = (await j('/v1/dev/register', { method: 'POST', body: JSON.stringify({ name: 'Copycat', email: 'x@copy.example' }) })).body;
  const stolen = await j('/v1/dev/submissions?versionCode=99&summary=x', { method: 'POST', headers: { Authorization: `Bearer ${other.apiKey}` }, body: apk(lingua) });
  assert.match(stolen.body.findings.map((f) => f.text).join(), /belongs to another developer/);
});

test('seed publishes the three demo apps', async () => {
  const { store } = createStoreServer({ dataDir: mkdtempSync(join(tmpdir(), 'store-')), adminToken: 'x' });
  assert.equal(seed(store).length, 3);
  assert.equal(store.search('will it rain later')[0].appId, 'com.trailweather.app');
  assert.equal(store.search('how do I make pancakes')[0].appId, 'com.recipelens.app');
});

test('every capability manifest in the repo passes the store checks', () => {
  const root = new URL('../../', import.meta.url).pathname;
  const files = [
    ...readdirSync(join(root, 'agent-core/src/main/resources/aurora/sim-apps')).map((f) => join(root, 'agent-core/src/main/resources/aurora/sim-apps', f)),
    join(root, 'agent-core/src/main/resources/aurora/system.capabilities.json'),
    join(root, 'android/samples/notes/src/main/assets/aurora-capabilities.json'),
    ...readdirSync(join(root, 'store/seed')).map((f) => join(root, 'store/seed', f)),
  ];
  for (const f of files) assert.deepEqual(validateManifest(JSON.parse(readFileSync(f, 'utf8'))), [], f);
  assert.ok(files.length >= 11);
});
