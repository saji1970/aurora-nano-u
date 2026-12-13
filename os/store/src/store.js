// The store's data and rules, separate from HTTP so tests can drive it directly.
import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes } from 'node:crypto';
import { mkdirSync, writeFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { readEntry, axmlStrings } from './zip.js';
import { autoReview } from './manifest.js';
import { rank } from './search.js';

const MAX_APK = 200 * 1024 * 1024;
const sha256 = (b) => createHash('sha256').update(b).digest('hex');

export class Store {
  constructor(dataDir) {
    this.dir = dataDir;
    mkdirSync(join(dataDir, 'apks'), { recursive: true });
    this.db = new DatabaseSync(join(dataDir, 'store.db'));
    this.db.exec(`
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS developers (
        id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL UNIQUE,
        key_hash TEXT NOT NULL UNIQUE, created TEXT NOT NULL DEFAULT (datetime('now')));
      CREATE TABLE IF NOT EXISTS apps (
        app_id TEXT PRIMARY KEY, developer_id INTEGER NOT NULL REFERENCES developers(id),
        live_submission INTEGER, installs INTEGER NOT NULL DEFAULT 0,
        rating_sum INTEGER NOT NULL DEFAULT 0, rating_count INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE IF NOT EXISTS submissions (
        id INTEGER PRIMARY KEY, app_id TEXT NOT NULL, developer_id INTEGER NOT NULL,
        name TEXT NOT NULL, version_name TEXT, version_code INTEGER NOT NULL,
        summary TEXT NOT NULL, category TEXT NOT NULL, manifest TEXT NOT NULL, findings TEXT NOT NULL,
        status TEXT NOT NULL, sha256 TEXT NOT NULL, size INTEGER NOT NULL, apk_path TEXT NOT NULL,
        review_note TEXT, created TEXT NOT NULL DEFAULT (datetime('now')), reviewed TEXT);
    `);
  }

  // ---- developers ----------------------------------------------------------------------
  registerDeveloper(name, email) {
    if (!name?.trim() || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email ?? '')) throw new StoreError(400, 'name and a valid email are required');
    const key = 'aur_' + randomBytes(24).toString('base64url');
    try {
      const r = this.db.prepare('INSERT INTO developers (name, email, key_hash) VALUES (?, ?, ?)').run(name.trim(), email.trim().toLowerCase(), sha256(key));
      return { id: Number(r.lastInsertRowid), name: name.trim(), apiKey: key };
    } catch (e) {
      if (/UNIQUE/.test(e.message)) throw new StoreError(409, 'a developer with that email already exists');
      throw e;
    }
  }

  developerByKey(key) {
    if (!key) return null;
    return this.db.prepare('SELECT id, name, email FROM developers WHERE key_hash = ?').get(sha256(key)) ?? null;
  }

  developerOverview(devId) {
    const apps = this.db.prepare('SELECT app_id, installs, live_submission FROM apps WHERE developer_id = ?').all(devId);
    const subs = this.db.prepare(`SELECT id, app_id, name, version_name, version_code, status, findings, review_note, created
                                  FROM submissions WHERE developer_id = ? ORDER BY id DESC LIMIT 50`).all(devId)
      .map((s) => ({ ...s, findings: JSON.parse(s.findings) }));
    return { apps, submissions: subs };
  }

  // ---- submissions -----------------------------------------------------------------------
  /** A developer uploads an APK. Runs the automated review and queues it (or rejects it). */
  submit(devId, apk, { versionCode, summary, category = 'Utilities' }) {
    if (!apk?.length) throw new StoreError(400, 'upload the APK as the request body');
    if (apk.length > MAX_APK) throw new StoreError(413, 'APK is over 200 MB');
    const vc = Number(versionCode);
    if (!Number.isInteger(vc) || vc < 1) throw new StoreError(400, 'versionCode must be a positive integer');
    if (!summary?.trim()) throw new StoreError(400, 'summary is required');

    let manifest;
    try {
      const raw = readEntry(apk, 'assets/aurora-capabilities.json');
      if (!raw) throw new StoreError(422, 'APK has no assets/aurora-capabilities.json; see os/sdk-spec');
      manifest = JSON.parse(raw.toString('utf8'));
    } catch (e) {
      if (e instanceof StoreError) throw e;
      throw new StoreError(422, `could not read the APK: ${e.message}`);
    }
    manifest.versionCode = vc;
    const axml = readEntry(apk, 'AndroidManifest.xml');
    const app = this.db.prepare('SELECT * FROM apps WHERE app_id = ?').get(manifest.appId ?? '');
    const live = app?.live_submission ? this.db.prepare('SELECT version_code AS versionCode FROM submissions WHERE id = ?').get(app.live_submission) : null;
    const findings = autoReview(manifest, {
      apkStrings: axml ? axmlStrings(axml) : null,
      previous: live,
      ownerOk: !app || app.developer_id === devId,
    });
    const status = findings.some((f) => f.level === 'block') ? 'rejected' : 'in_review';
    const hash = sha256(apk);
    const path = join('apks', `${(manifest.appId ?? 'invalid').replace(/[^a-zA-Z0-9._]/g, '_')}-${vc}-${hash.slice(0, 12)}.apk`);
    if (status !== 'rejected') writeFileSync(join(this.dir, path), apk);
    const r = this.db.prepare(`INSERT INTO submissions (app_id, developer_id, name, version_name, version_code, summary, category,
        manifest, findings, status, sha256, size, apk_path, review_note) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`)
      .run(String(manifest.appId ?? ''), devId, String(manifest.appName ?? ''), String(manifest.versionName ?? ''), vc, summary.trim(),
        category, JSON.stringify(manifest), JSON.stringify(findings), status, hash, apk.length, path,
        status === 'rejected' ? 'Rejected by automated checks' : null);
    return { id: Number(r.lastInsertRowid), appId: manifest.appId, status, findings };
  }

  reviewQueue() {
    return this.db.prepare(`SELECT s.id, s.app_id, s.name, s.version_name, s.version_code, s.summary, s.category, s.findings,
        s.manifest, s.size, s.created, d.name AS developer FROM submissions s JOIN developers d ON d.id = s.developer_id
        WHERE s.status = 'in_review' ORDER BY s.id`).all()
      .map((s) => ({ ...s, findings: JSON.parse(s.findings), manifest: JSON.parse(s.manifest) }));
  }

  /** A human reviewer approves (publishes) or rejects a queued submission. */
  decide(submissionId, decision, note = '') {
    const s = this.db.prepare('SELECT * FROM submissions WHERE id = ?').get(submissionId);
    if (!s) throw new StoreError(404, 'no such submission');
    if (s.status !== 'in_review') throw new StoreError(409, `submission is ${s.status}, not in review`);
    if (decision === 'reject') {
      if (!note.trim()) throw new StoreError(400, 'say why it is rejected, the developer sees this note');
      this.db.prepare("UPDATE submissions SET status='rejected', review_note=?, reviewed=datetime('now') WHERE id=?").run(note, s.id);
      return { id: s.id, status: 'rejected' };
    }
    if (decision !== 'approve') throw new StoreError(400, "decision must be 'approve' or 'reject'");
    this.db.exec('BEGIN');
    try {
      this.db.prepare("UPDATE submissions SET status='published', review_note=?, reviewed=datetime('now') WHERE id=?").run(note || null, s.id);
      this.db.prepare("UPDATE submissions SET status='superseded' WHERE app_id=? AND status='published' AND id<>?").run(s.app_id, s.id);
      this.db.prepare(`INSERT INTO apps (app_id, developer_id, live_submission) VALUES (?,?,?)
                       ON CONFLICT(app_id) DO UPDATE SET live_submission=excluded.live_submission`).run(s.app_id, s.developer_id, s.id);
      this.db.exec('COMMIT');
    } catch (e) { this.db.exec('ROLLBACK'); throw e; }
    return { id: s.id, status: 'published' };
  }

  // ---- device and catalogue API ----------------------------------------------------------
  published() {
    return this.db.prepare(`SELECT a.app_id, a.installs, a.rating_sum, a.rating_count, s.*, d.name AS developer
        FROM apps a JOIN submissions s ON s.id = a.live_submission JOIN developers d ON d.id = a.developer_id`).all()
      .map((r) => ({ ...r, manifest: JSON.parse(r.manifest) }));
  }

  listing(r) {
    return {
      appId: r.app_id, name: r.name, developer: r.developer, summary: r.summary, category: r.category,
      versionName: r.version_name, versionCode: r.version_code, sizeBytes: r.size, sha256: r.sha256,
      downloadUrl: `/v1/apps/${r.app_id}/download`, installs: r.installs,
      rating: r.rating_count ? Math.round((r.rating_sum / r.rating_count) * 10) / 10 : null,
      capabilities: r.manifest.capabilities.map((c) => c.title),
      permissions: [...new Set(r.manifest.capabilities.flatMap((c) => c.permissions ?? []))],
      disclosures: r.manifest.disclosures ?? [],
    };
  }

  catalog(category) {
    return this.published().filter((r) => !category || r.category === category)
      .sort((a, b) => b.installs - a.installs || a.name.localeCompare(b.name)).map((r) => this.listing(r));
  }

  search(q, limit = 10) {
    const apps = this.published().map((r) => ({ ...r, name: r.name, summary: r.summary, category: r.category, manifest: r.manifest }));
    return rank(apps, q, Math.min(Number(limit) || 10, 50)).map((r) => this.listing(r));
  }

  app(appId) { return this.published().find((r) => r.app_id === appId) ?? null; }

  download(appId) {
    const r = this.app(appId);
    if (!r) return null;
    this.db.prepare('UPDATE apps SET installs = installs + 1 WHERE app_id = ?').run(appId);
    return { bytes: readFileSync(join(this.dir, r.apk_path)), name: `${appId}-${r.version_code}.apk` };
  }

  rate(appId, stars) {
    const n = Number(stars);
    if (!this.app(appId)) throw new StoreError(404, 'no such app');
    if (!Number.isInteger(n) || n < 1 || n > 5) throw new StoreError(400, 'stars must be 1-5');
    this.db.prepare('UPDATE apps SET rating_sum = rating_sum + ?, rating_count = rating_count + 1 WHERE app_id = ?').run(n, appId);
  }
}

export class StoreError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}
