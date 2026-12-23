// Generates the four PNG icons with no external packages. Not a build step:
// the generated files are committed and the app never runs this script.
import zlib from 'node:zlib';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const outDir = path.join(here, '..', 'icons');

const CRC_TABLE = new Int32Array(256);
for (let n = 0; n < 256; n += 1) {
  let c = n;
  for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  CRC_TABLE[n] = c;
}

function crc32(buffer) {
  let c = -1;
  for (let i = 0; i < buffer.length; i += 1) c = CRC_TABLE[(c ^ buffer[i]) & 0xff] ^ (c >>> 8);
  return (c ^ -1) >>> 0;
}

function chunk(type, data) {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length, 0);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body), 0);
  return Buffer.concat([length, body, crc]);
}

function encodePng(size, rgba) {
  const stride = size * 4;
  const raw = Buffer.alloc((stride + 1) * size);
  for (let y = 0; y < size; y += 1) {
    raw[y * (stride + 1)] = 0;
    rgba.copy(raw, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const idat = zlib.deflateSync(raw, { level: 9 });
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', idat),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

const BG = [0x08, 0x09, 0x0f];
const SURFACE = [0x11, 0x15, 0x2a];
const SURFACE_ALT = [0x1a, 0x20, 0x35];
const ACCENT = [0x7b, 0x5c, 0xff];
const ACCENT_ALT = [0x91, 0x51, 0xcc];

function mix(a, b, t) {
  return [0, 1, 2].map((i) => Math.round(a[i] + (b[i] - a[i]) * t));
}

function insideRoundedRect(x, y, radius) {
  const left = radius;
  const right = 1 - radius;
  const top = radius;
  const bottom = 1 - radius;
  const cx = x < left ? left : x > right ? right : x;
  const cy = y < top ? top : y > bottom ? bottom : y;
  const dx = x - cx;
  const dy = y - cy;
  return dx * dx + dy * dy <= radius * radius;
}

function insideTriangle(px, py, a, b, c) {
  const d1 = (px - b[0]) * (a[1] - b[1]) - (a[0] - b[0]) * (py - b[1]);
  const d2 = (px - c[0]) * (b[1] - c[1]) - (b[0] - c[0]) * (py - c[1]);
  const d3 = (px - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (py - a[1]);
  const hasNeg = d1 < 0 || d2 < 0 || d3 < 0;
  const hasPos = d1 > 0 || d2 > 0 || d3 > 0;
  return !(hasNeg && hasPos);
}

function render(size, maskable) {
  const rgba = Buffer.alloc(size * size * 4);
  const samples = 4;
  const scale = maskable ? 0.82 : 1;
  const around = (v) => 0.5 + (v - 0.5) * scale;
  const a = [around(0.41), around(0.30)];
  const b = [around(0.41), around(0.70)];
  const c = [around(0.70), around(0.50)];

  for (let y = 0; y < size; y += 1) {
    for (let x = 0; x < size; x += 1) {
      let r = 0;
      let g = 0;
      let bl = 0;
      let alpha = 0;
      for (let sy = 0; sy < samples; sy += 1) {
        for (let sx = 0; sx < samples; sx += 1) {
          const px = (x + (sx + 0.5) / samples) / size;
          const py = (y + (sy + 0.5) / samples) / size;
          if (!maskable && !insideRoundedRect(px, py, 0.235)) continue;
          let color = BG;
          const dx = px - 0.5;
          const dy = py - 0.5;
          const discRadius = maskable ? 0.295 : 0.345;
          if (dx * dx + dy * dy <= discRadius * discRadius) {
            color = SURFACE_ALT;
            if (insideTriangle(px, py, a, b, c)) {
              const t = Math.min(1, Math.max(0, (px - a[0]) / (c[0] - a[0])));
              color = mix(ACCENT, ACCENT_ALT, t);
            }
          }
          r += color[0];
          g += color[1];
          bl += color[2];
          alpha += 255;
        }
      }
      const count = samples * samples;
      const index = (y * size + x) * 4;
      if (alpha === 0) continue;
      rgba[index] = Math.round(r / (alpha / 255));
      rgba[index + 1] = Math.round(g / (alpha / 255));
      rgba[index + 2] = Math.round(bl / (alpha / 255));
      rgba[index + 3] = Math.round(alpha / count);
    }
  }
  return encodePng(size, rgba);
}

fs.mkdirSync(outDir, { recursive: true });
for (const [file, size, maskable] of [
  ['icon-180.png', 180, false],
  ['icon-192.png', 192, false],
  ['icon-512.png', 512, false],
  ['icon-512-maskable.png', 512, true],
]) {
  fs.writeFileSync(path.join(outDir, file), render(size, maskable));
  console.log(`${file} (${size}x${size})`);
}
