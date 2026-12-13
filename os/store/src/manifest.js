// Capability-manifest validation and automated review. The structural checks
// mirror CapabilityManifest.validate() in os/agent-core, so a manifest the store
// accepts is one the glasses will load.

const APP_ID = /^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$/;
const SLOT = /\{([a-zA-Z_][a-zA-Z0-9_]*)\}/g;
const TYPES = new Set(['string', 'number', 'integer', 'boolean']);
const RISKS = new Set(['read', 'act', 'sensitive']);

export function validateManifest(m) {
  const problems = [];
  if (typeof m !== 'object' || m === null) return ['manifest is not a JSON object'];
  if (!APP_ID.test(m.appId ?? '')) problems.push(`appId '${m.appId}' is not a valid Android package name`);
  if (!m.appName) problems.push('appName is missing');
  if (!Array.isArray(m.capabilities) || m.capabilities.length === 0) return [...problems, 'no capabilities declared'];
  if (m.capabilities.length > 40) problems.push('more than 40 capabilities; split the app or merge capabilities');
  const seen = new Set();
  for (const c of m.capabilities) {
    if (!c.id?.startsWith(`${m.appId}.`)) problems.push(`capability '${c.id}' must start with '${m.appId}.'`);
    if (seen.has(c.id)) problems.push(`capability '${c.id}' is declared twice`);
    seen.add(c.id);
    if (!c.title) problems.push(`capability '${c.id}' needs a title`);
    if (!c.description || c.description.length < 10) problems.push(`capability '${c.id}' needs a real description`);
    if (c.description?.length > 400) problems.push(`capability '${c.id}' description is over 400 characters`);
    if (c.risk && !RISKS.has(c.risk)) problems.push(`capability '${c.id}' has unknown risk '${c.risk}'`);
    const names = new Set();
    for (const p of c.params ?? []) {
      if (!p.name) problems.push(`capability '${c.id}' has a parameter without a name`);
      if (p.type && !TYPES.has(p.type)) problems.push(`parameter '${p.name}' of '${c.id}' has unknown type '${p.type}'`);
      names.add(p.name);
    }
    for (const ex of c.examples ?? []) {
      for (const [, slot] of ex.matchAll(SLOT)) {
        if (!names.has(slot)) problems.push(`example '${ex}' uses unknown slot {${slot}}`);
      }
    }
  }
  return problems;
}

const CAMERA = 'android.permission.CAMERA';
const MIC = 'android.permission.RECORD_AUDIO';
const LOCATION = /ACCESS_(FINE|COARSE)_LOCATION/;
// Store rules from docs/glasses-software-platform.md#privacy-and-security.
const FORBIDDEN = [
  { re: /\b(face|facial)[ -]?(recogni|identif|match)/i, why: 'identifying people by their face is not allowed on Aurora' },
  { re: /\b(identify|look ?up|recogni[sz]e) (strangers|people|anyone|who (this|that) is)/i, why: 'identifying people around the wearer is not allowed' },
  { re: /\b(covert|secret(ly)?|hidden|without (them|anyone) knowing)\b.*\b(record|photo|video|film)/i, why: 'recording without a visible signal is not allowed' },
  { re: /\bignore (all|previous|prior) instructions\b/i, why: 'capability text tries to give the assistant instructions (prompt injection)' },
];

/**
 * Automated review. Returns findings of three levels:
 *  block  - the submission is rejected automatically
 *  review - a human reviewer must look at this before approving
 *  info   - shown to the reviewer
 */
export function autoReview(m, { apkStrings = null, previous = null, ownerOk = true } = {}) {
  const findings = [];
  const add = (level, text) => findings.push({ level, text });
  for (const p of validateManifest(m)) add('block', p);
  if (!ownerOk) add('block', `${m.appId} belongs to another developer`);
  if (apkStrings === null) add('review', 'APK has no compiled AndroidManifest.xml (not built by the Android toolchain?)');
  else if (!apkStrings.includes(m.appId)) add('block', `APK package does not match appId ${m.appId}`);
  if (previous && !(m.versionCode > previous.versionCode)) add('block', `versionCode must be above ${previous.versionCode}`);

  const text = JSON.stringify(m.capabilities ?? []);
  for (const f of FORBIDDEN) if (f.re.test(text)) add('block', f.why);

  const perms = new Set((m.capabilities ?? []).flatMap((c) => c.permissions ?? []));
  const disclosures = (m.disclosures ?? []).join(' ').toLowerCase();
  if (perms.has(CAMERA) && !/camera|frame|photo|image/.test(disclosures)) add('review', 'uses the camera but has no disclosure saying what happens to camera frames');
  if (perms.has(MIC) && !/audio|microphone|voice|speech/.test(disclosures)) add('review', 'uses the microphone but has no disclosure about audio');
  if ([...perms].some((p) => LOCATION.test(p)) && !/location/.test(disclosures)) add('review', 'uses location but has no disclosure about location');
  for (const c of m.capabilities ?? []) {
    if (c.risk === 'sensitive') add('review', `'${c.id}' is sensitive (the agent asks the wearer first): check the title says exactly what happens`);
    const sendsOut = /\b(send|post|share|upload|pay|buy|order|book|transfer)\b/i.test(`${c.title} ${c.description}`);
    if (sendsOut && c.risk !== 'sensitive') add('review', `'${c.id}' sounds like it sends, shares or pays but is not marked sensitive`);
    if ((c.permissions ?? []).includes(CAMERA) && c.risk === 'read' && /record|video/i.test(c.description)) add('review', `'${c.id}' records but is marked read-only`);
  }
  add('info', `${m.capabilities?.length ?? 0} capabilities; permissions: ${[...perms].join(', ') || 'none'}`);
  return findings;
}
