/**
 * The Chili card's strip, drawn per person like Apple Card's colour wash: a dark brushed-metal plate, a soft
 * glow mixed from what you eat (chili red for restaurants, caramel for coffee, wine for bars, plus your type's
 * accent) and the chili mark pressed into the metal. Pure TypeScript with Node's zlib; no image libraries.
 */
import zlib from "node:zlib";

export type Mask = { w: number; h: number; data: Uint8Array };
type RGB = [number, number, number];
export type Glow = { x: number; y: number; r: number; color: RGB; strength: number };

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

const CHILI: RGB = [229, 67, 45], CARAMEL: RGB = [214, 140, 62], WINE: RGB = [176, 28, 64];

/** Where the glows sit and how strong, from the shares of restaurants, coffee and bars, plus the type's accent. */
export function glowsFor(mix: { restaurant: number; coffee: number; bar: number }, accent: RGB, level = 2): Glow[] {
  const total = mix.restaurant + mix.coffee + mix.bar;
  const m = total > 0 ? mix : { restaurant: 0.6, coffee: 0.3, bar: 0.1 };
  const g: Glow[] = [];
  if (m.restaurant > 0.04) g.push({ x: 0.74, y: 1.02, r: 0.2 + 0.22 * m.restaurant, color: CHILI, strength: 0.45 + 0.4 * m.restaurant });
  if (m.coffee > 0.04) g.push({ x: 0.97, y: 0.12, r: 0.16 + 0.2 * m.coffee, color: CARAMEL, strength: 0.35 + 0.45 * m.coffee });
  if (m.bar > 0.04) g.push({ x: 0.46, y: 1.12, r: 0.16 + 0.2 * m.bar, color: WINE, strength: 0.4 + 0.45 * m.bar });
  g.push({ x: 0.9, y: 0.78, r: 0.1, color: accent, strength: 0.5 });
  // The spice level turns the glow up: dimmer at Mild, brightest at Reaper.
  const boost = 0.75 + 0.125 * Math.max(0, Math.min(4, level));
  return g.map((x) => ({ ...x, strength: Math.min(1, x.strength * boost) }));
}

/** One strip image (PNG) at a given scale: 375 × 123 points. */
export function renderStrip(scale: number, glows: Glow[], mask: Mask | null): Buffer {
  const W = 375 * scale, H = 123 * scale;
  const px = new Uint8Array(W * H * 3);
  const top: RGB = [42, 9, 16], bottom: RGB = [16, 4, 8];
  const mk = mask ? scaleMask(mask, Math.round(H * 0.8)) : null;
  const mx = mk ? W - mk.w - Math.round(24 * scale) : 0, my = mk ? Math.round((H - mk.h) / 2) : 0;
  const off = Math.max(1, Math.round(scale * 0.8));
  const at = (x: number, y: number) => (mk && x >= 0 && y >= 0 && x < mk.w && y < mk.h ? mk.data[y * mk.w + x] / 255 : 0);
  for (let y = 0; y < H; y++) {
    const ty = y / (H - 1);
    const streak = (hash(7, Math.floor(y / Math.max(1, scale))) - 0.5) * 3.5;   // brushed metal, along the card
    for (let x = 0; x < W; x++) {
      const tx = x / (W - 1);
      const t = Math.min(1, Math.max(0, ty * 0.7 + tx * 0.3));
      let c: RGB = [top[0] + (bottom[0] - top[0]) * t, top[1] + (bottom[1] - top[1]) * t, top[2] + (bottom[2] - top[2]) * t];
      for (const g of glows) {
        const dx = (tx - g.x) * (W / H), dy = ty - g.y;
        const sig = g.r * 2.2;
        const k = g.strength * Math.exp(-(dx * dx + dy * dy) / (2 * sig * sig));
        if (k < 0.002) continue;
        // Screen blend: light adds without ever clipping to flat white.
        c = [255 - ((255 - c[0]) * (255 - g.color[0] * k)) / 255, 255 - ((255 - c[1]) * (255 - g.color[1] * k)) / 255, 255 - ((255 - c[2]) * (255 - g.color[2] * k)) / 255];
      }
      const grain = streak + (hash(x, y) - 0.5) * 3;
      // The mark, pressed into the metal: a faint lift, light on its upper-left edges, shade on the lower-right.
      let lift = 0;
      if (mk) {
        const lx = x - mx, ly = y - my;
        const a = at(lx, ly);
        const hi = Math.max(0, a - at(lx + off, ly + off)), lo = Math.max(0, at(lx - off, ly - off) - a);
        lift = a * 16 + hi * 70 - lo * 45;
      }
      const i = (y * W + x) * 3;
      px[i] = Math.max(0, Math.min(255, c[0] + grain + lift));
      px[i + 1] = Math.max(0, Math.min(255, c[1] + grain + lift * 0.92));
      px[i + 2] = Math.max(0, Math.min(255, c[2] + grain + lift * 0.88));
    }
  }
  return png(W, H, px);
}
