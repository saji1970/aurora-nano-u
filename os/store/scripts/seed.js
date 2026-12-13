// Fills a store with the demo apps in os/store/seed/, as if three outside
// developers had submitted them and a reviewer had approved them.
//   npm run seed            (uses STORE_DATA or ./data)
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Store } from '../src/store.js';
import { makeZip } from '../src/zip.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const SEED = join(HERE, '..', 'seed');
const META = {
  'com.lingua.translate': { dev: ['Lingua Labs', 'dev@lingua.example'], summary: 'Translate signs, menus and conversations in front of you, offline in 40 languages.', category: 'Travel', versionCode: 21 },
  'com.trailweather.app': { dev: ['Trail Weather Co', 'apps@trailweather.example'], summary: 'Hyper-local weather and rain alerts at a glance.', category: 'Weather', versionCode: 142 },
  'com.recipelens.app': { dev: ['RecipeLens', 'hello@recipelens.example'], summary: 'Look at an ingredient, get a recipe, cook hands-free step by step.', category: 'Food', versionCode: 9 },
};

export function seed(store) {
  const out = [];
  for (const f of readdirSync(SEED).filter((x) => x.endsWith('.json'))) {
    const manifestText = readFileSync(join(SEED, f), 'utf8');
    const appId = JSON.parse(manifestText).appId;
    const meta = META[appId];
    if (!meta || store.app(appId)) continue;
    let dev;
    try { dev = store.registerDeveloper(...meta.dev); } catch { continue; }
    // A stand-in APK: a real one would be built by Gradle with the SDK (os/android/samples).
    const apk = makeZip({ 'assets/aurora-capabilities.json': manifestText, 'classes.dex': Buffer.alloc(2048, 1) });
    const sub = store.submit(dev.id, apk, meta);
    if (sub.status === 'in_review') store.decide(sub.id, 'approve', 'Seed app');
    out.push(`${appId}: ${sub.status === 'in_review' ? 'published' : sub.status}`);
  }
  return out;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const store = new Store(process.env.STORE_DATA ?? join(HERE, '..', 'data'));
  console.log(seed(store).join('\n') || 'already seeded');
}
