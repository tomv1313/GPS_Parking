import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DIST_DIR = path.resolve(__dirname, '..', 'dist');
const COMPRESSIBLE_EXTS = new Set(['.js', '.css', '.html', '.svg', '.json', '.webmanifest']);
const MIN_BYTES = 1024;

function walk(dir) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walk(full));
    else if (entry.isFile()) out.push(full);
  }
  return out;
}

let filesCompressed = 0;
let rawTotal = 0;
let brTotal = 0;
let gzTotal = 0;

for (const filePath of walk(DIST_DIR)) {
  const ext = path.extname(filePath).toLowerCase();
  if (!COMPRESSIBLE_EXTS.has(ext)) continue;
  const raw = fs.readFileSync(filePath);
  if (raw.byteLength < MIN_BYTES) continue;

  const br = zlib.brotliCompressSync(raw, {
    params: {
      [zlib.constants.BROTLI_PARAM_QUALITY]: 11,
      [zlib.constants.BROTLI_PARAM_MODE]: zlib.constants.BROTLI_MODE_TEXT,
    },
  });
  const gz = zlib.gzipSync(raw, { level: 9 });

  if (br.byteLength < raw.byteLength) {
    fs.writeFileSync(`${filePath}.br`, br);
  }
  if (gz.byteLength < raw.byteLength) {
    fs.writeFileSync(`${filePath}.gz`, gz);
  }
  filesCompressed += 1;
  rawTotal += raw.byteLength;
  brTotal += Math.min(br.byteLength, raw.byteLength);
  gzTotal += Math.min(gz.byteLength, raw.byteLength);
}

console.log(
  `Pre-compressed ${filesCompressed} assets: raw ${(rawTotal / 1024).toFixed(1)} KB -> gz ${(gzTotal / 1024).toFixed(1)} KB -> br ${(brTotal / 1024).toFixed(1)} KB`,
);
