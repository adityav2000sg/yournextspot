/**
 * The Chili card's strip: a plate in your eating type's card colour with the chili mark pressed into it.
 * Pure TypeScript with Node's zlib; no image libraries.
 */
import zlib from "node:zlib";

export type Mask = { w: number; h: number; data: Uint8Array };
type RGB = [number, number, number];

/** The mark mask file: uint16 width, uint16 height, then deflated 8-bit alpha. */
export function readMask(buf: Buffer): Mask {
  const w = buf.readUInt16LE(0), h = buf.readUInt16LE(2);
  return { w, h, data: new Uint8Array(zlib.inflateSync(buf.subarray(4))) };
}

function scaleMask(m: Mask, h: number): Mask {
  const w = Math.max(1, Math.round((m.w * h) / m.h));
  const out = new Uint8Array(w * h);
  const sx = m.w / w, sy = m.h / h;
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      // Box filter over the source pixels this one covers.
      const x0 = Math.floor(x * sx), x1 = Math.max(x0 + 1, Math.floor((x + 1) * sx));
      const y0 = Math.floor(y * sy), y1 = Math.max(y0 + 1, Math.floor((y + 1) * sy));
      let sum = 0, cnt = 0;
      for (let yy = y0; yy < y1 && yy < m.h; yy++) for (let xx = x0; xx < x1 && xx < m.w; xx++) { sum += m.data[yy * m.w + xx]; cnt++; }
      out[y * w + x] = cnt ? Math.round(sum / cnt) : 0;
    }
  }
  return { w, h, data: out };
}

const CRC = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(b: Buffer) {
  let c = 0xffffffff;
  for (const x of b) c = CRC[(c ^ x) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type: string, data: Buffer) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const td = Buffer.concat([Buffer.from(type, "ascii"), data]);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td));
  return Buffer.concat([len, td, crc]);
}
export function png(w: number, h: number, rgb: Uint8Array): Buffer {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) {
    raw[y * (w * 3 + 1)] = 0;
    Buffer.from(rgb.buffer, rgb.byteOffset + y * w * 3, w * 3).copy(raw, y * (w * 3 + 1) + 1);
  }
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr), chunk("IDAT", zlib.deflateSync(raw, { level: 9 })), chunk("IEND", Buffer.alloc(0)),
  ]);
}

function hash(x: number, y: number) {
  let h = (x * 374761393 + y * 668265263) | 0;
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967295;
}

/**
 * One strip image (PNG) at a given scale, 375 × 123 points, in the card's own colour: a tone-on-tone plate with
 * a soft diagonal light, a fine brushed grain like anodised metal, and the chili mark pressed in. No glows.
 */
export function renderStrip(scale: number, base: RGB, mask: Mask | null): Buffer {
  const W = 375 * scale, H = 123 * scale;
  const px = new Uint8Array(W * H * 3);
  const lum = 0.2126 * base[0] + 0.7152 * base[1] + 0.0722 * base[2];
  const light = lum > 150;
  const mk = mask ? scaleMask(mask, Math.round(H * 0.8)) : null;
  const mx = mk ? W - mk.w - Math.round(24 * scale) : 0, my = mk ? Math.round((H - mk.h) / 2) : 0;
  const off = Math.max(1, Math.round(scale * 0.8));
  const at = (x: number, y: number) => (mk && x >= 0 && y >= 0 && x < mk.w && y < mk.h ? mk.data[y * mk.w + x] / 255 : 0);
  // How strong the light and the emboss are: gentler on light cards, where they show more.
  const sheen = light ? 10 : 16, rise = light ? -10 : 12, hiK = light ? 34 : 60, loK = light ? 40 : 40;
  for (let y = 0; y < H; y++) {
    const ty = y / (H - 1);
    const streak = (hash(7, Math.floor(y / Math.max(1, scale))) - 0.5) * (light ? 2 : 3);
    for (let x = 0; x < W; x++) {
      const tx = x / (W - 1);
      // A broad diagonal light from top left, fading to the plain colour at the bottom so it meets the card.
      const d = tx * 0.55 + ty * 0.45;
      const lightBand = Math.exp(-((d - 0.28) ** 2) / 0.05) * sheen * (1 - ty * 0.6);
      const shade = -6 * Math.max(0, d - 0.6);
      const grain = streak + (hash(x, y) - 0.5) * 2.4;
      let lift = 0;
      if (mk) {
        const lx = x - mx, ly = y - my;
        const a = at(lx, ly);
        const hi = Math.max(0, a - at(lx + off, ly + off)), lo = Math.max(0, at(lx - off, ly - off) - a);
        lift = a * rise + hi * hiK - lo * loK;
      }
      const v = lightBand + shade + grain + lift;
      const i = (y * W + x) * 3;
      px[i] = Math.max(0, Math.min(255, base[0] + v));
      px[i + 1] = Math.max(0, Math.min(255, base[1] + v));
      px[i + 2] = Math.max(0, Math.min(255, base[2] + v));
    }
  }
  return png(W, H, px);
}
