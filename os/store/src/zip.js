// Minimal ZIP reader and writer (an APK is a ZIP). No dependencies.
// Reads stored and deflated entries; enough to pull assets/aurora-capabilities.json
// and AndroidManifest.xml out of an uploaded APK.
import { inflateRawSync, deflateRawSync, crc32 } from 'node:zlib';

export function listEntries(buf) {
  const eocd = findEocd(buf);
  const count = buf.readUInt16LE(eocd + 10);
  let p = buf.readUInt32LE(eocd + 16);
  const out = [];
  for (let i = 0; i < count; i++) {
    if (buf.readUInt32LE(p) !== 0x02014b50) throw new Error('bad central directory');
    const method = buf.readUInt16LE(p + 10);
    const compSize = buf.readUInt32LE(p + 20);
    const size = buf.readUInt32LE(p + 24);
    const nameLen = buf.readUInt16LE(p + 28), extraLen = buf.readUInt16LE(p + 30), commentLen = buf.readUInt16LE(p + 32);
    const localOffset = buf.readUInt32LE(p + 42);
    const name = buf.toString('utf8', p + 46, p + 46 + nameLen);
    out.push({ name, method, compSize, size, localOffset });
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}

export function readEntry(buf, name, maxBytes = 4 * 1024 * 1024) {
  const e = listEntries(buf).find((x) => x.name === name);
  if (!e) return null;
  if (e.size > maxBytes) throw new Error(`${name} is too large`);
  const p = e.localOffset;
  if (buf.readUInt32LE(p) !== 0x04034b50) throw new Error('bad local header');
  const start = p + 30 + buf.readUInt16LE(p + 26) + buf.readUInt16LE(p + 28);
  const data = buf.subarray(start, start + e.compSize);
  if (e.method === 0) return Buffer.from(data);
  if (e.method === 8) return inflateRawSync(data, { maxOutputLength: maxBytes });
  throw new Error(`unsupported compression method ${e.method}`);
}

function findEocd(buf) {
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) return i;
  }
  throw new Error('not a zip/APK file');
}

/** Builds a ZIP from {name: Buffer|string}. Used by the seed script and tests. */
export function makeZip(files) {
  const locals = [], centrals = [];
  let offset = 0;
  for (const [name, content] of Object.entries(files)) {
    const data = Buffer.isBuffer(content) ? content : Buffer.from(content);
    const comp = deflateRawSync(data);
    const crc = crc32(data);
    const nameBuf = Buffer.from(name);
    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0); lh.writeUInt16LE(20, 4); lh.writeUInt16LE(8, 8);
    lh.writeUInt32LE(crc, 14); lh.writeUInt32LE(comp.length, 18); lh.writeUInt32LE(data.length, 22); lh.writeUInt16LE(nameBuf.length, 26);
    const ch = Buffer.alloc(46);
    ch.writeUInt32LE(0x02014b50, 0); ch.writeUInt16LE(20, 4); ch.writeUInt16LE(20, 6); ch.writeUInt16LE(8, 10);
    ch.writeUInt32LE(crc, 16); ch.writeUInt32LE(comp.length, 20); ch.writeUInt32LE(data.length, 24); ch.writeUInt16LE(nameBuf.length, 28);
    ch.writeUInt32LE(offset, 42);
    locals.push(lh, nameBuf, comp);
    centrals.push(ch, nameBuf);
    offset += 30 + nameBuf.length + comp.length;
  }
  const cd = Buffer.concat(centrals);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(Object.keys(files).length, 8); end.writeUInt16LE(Object.keys(files).length, 10);
  end.writeUInt32LE(cd.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, cd, end]);
}

/**
 * Strings in a compiled (binary XML) AndroidManifest.xml's string pool. The
 * package name is always one of them, so the store can check that the APK's
 * package matches the capability manifest's appId without a full AXML parser.
 */
export function axmlStrings(buf) {
  if (buf.length < 8 || buf.readUInt16LE(0) !== 0x0003) return null; // RES_XML_TYPE
  const p = buf.readUInt16LE(2); // header size of XML chunk = start of first sub-chunk
  if (buf.readUInt16LE(p) !== 0x0001) return null; // RES_STRING_POOL_TYPE
  const count = buf.readUInt32LE(p + 8);
  const flags = buf.readUInt32LE(p + 16);
  const stringsStart = p + buf.readUInt32LE(p + 20);
  const utf8 = (flags & 0x100) !== 0;
  const out = [];
  for (let i = 0; i < count; i++) {
    let q = stringsStart + buf.readUInt32LE(p + buf.readUInt16LE(p + 2) + i * 4);
    if (utf8) {
      let n = buf[q++]; if (n & 0x80) q++; // utf16 length (skipped)
      let len = buf[q++]; if (len & 0x80) len = ((len & 0x7f) << 8) | buf[q++];
      out.push(buf.toString('utf8', q, q + len));
    } else {
      let len = buf.readUInt16LE(q); q += 2;
      if (len & 0x8000) { len = ((len & 0x7fff) << 16) | buf.readUInt16LE(q); q += 2; }
      out.push(buf.toString('utf16le', q, q + len * 2));
    }
  }
  return out;
}
