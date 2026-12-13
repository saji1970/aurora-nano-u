// Capability search: the glasses ask for a *need* ("translate this sign"),
// not an app name, so apps are ranked by BM25 over their capability text.
const STOP = new Set(('a an the to of and or for in on at is it me my i you your this that with what please can could ' +
  'would be do from by as are was will user use when there some about up').split(' '));

export function tokenize(s) {
  return (s ?? '').toLowerCase().split(/[^a-z0-9]+/).filter((w) => w.length > 1 && !STOP.has(w)).map(stem);
}
function stem(w) {
  if (w.length > 5 && w.endsWith('ing')) return w.slice(0, -3);
  if (w.length > 4 && w.endsWith('ies')) return w.slice(0, -3) + 'y';
  if (w.length > 4 && w.endsWith('es') && !w.endsWith('ses')) return w.slice(0, -1);
  if (w.length > 3 && w.endsWith('s') && !w.endsWith('ss')) return w.slice(0, -1);
  if (w.length > 4 && w.endsWith('ed')) return w.slice(0, -2);
  return w;
}

export function docText(app) {
  const m = app.manifest;
  return [app.name, app.name, app.summary, app.category,
    ...m.capabilities.flatMap((c) => [c.title, c.title, c.description, ...(c.examples ?? []).map((e) => e.replace(/\{[^}]+\}/g, ' '))])].join(' ');
}

export function rank(apps, query, limit = 10) {
  const q = new Set(tokenize(query));
  if (q.size === 0) return [];
  const docs = apps.map((a) => ({ a, terms: tokenize(docText(a)) }));
  const n = docs.length, avg = docs.reduce((s, d) => s + d.terms.length, 0) / Math.max(n, 1);
  const df = new Map();
  for (const d of docs) for (const t of new Set(d.terms)) if (q.has(t)) df.set(t, (df.get(t) ?? 0) + 1);
  const k1 = 1.2, b = 0.75;
  return docs.map(({ a, terms }) => {
    const tf = new Map();
    for (const t of terms) tf.set(t, (tf.get(t) ?? 0) + 1);
    let score = 0;
    for (const t of q) {
      const f = tf.get(t); if (!f) continue;
      const idf = Math.log(1 + (n - df.get(t) + 0.5) / (df.get(t) + 0.5));
      score += idf * (f * (k1 + 1)) / (f + k1 * (1 - b + (b * terms.length) / avg));
    }
    return { a, score };
  }).filter((x) => x.score > 0).sort((x, y) => y.score - x.score).slice(0, limit).map((x) => x.a);
}
