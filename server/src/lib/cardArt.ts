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

// ---- The poster card (iOS 27 poster passes): the whole card face is art.
// The idea: Chili seen through a thermal camera. The chili mark is the hot object, what you eat warms the room
// around it, and your spice level sets how hot it all burns, from a dull ember at Mild to white-hot at Reaper.
// A frozen heat-haze ripple runs through it so it reads as heat, not a flat gradient. Wallet passes can't move,
// so the shimmer is baked into the picture.

/** The thermal ramp, chili colours only: near-black wine, burgundy, chili red, orange, amber, cream. */
const RAMP: [number, RGB][] = [
  [0, [14, 3, 7]], [0.18, [44, 7, 16]], [0.36, [104, 14, 32]], [0.54, [178, 30, 38]],
  [0.7, [226, 78, 38]], [0.83, [246, 140, 64]], [0.93, [252, 200, 130]], [1, [255, 242, 224]],
];
export function thermal(t: number): RGB {
  const v = Math.max(0, Math.min(1, t));
  for (let i = 1; i < RAMP.length; i++) {
    const [t1, c1] = RAMP[i];
    if (v <= t1) {
      const [t0, c0] = RAMP[i - 1];
      const k = (v - t0) / (t1 - t0);
      const s = k * k * (3 - 2 * k); // smooth between stops, so no visible bands
      return [c0[0] + (c1[0] - c0[0]) * s, c0[1] + (c1[1] - c0[1]) * s, c0[2] + (c1[2] - c0[2]) * s];
    }
  }
  return RAMP[RAMP.length - 1][1];
}

/** Three box blurs in a row ≈ a gaussian. Running sums, so the radius doesn't cost anything. */
function blur(src: Float32Array, w: number, h: number, r: number): Float32Array {
  let a = Float32Array.from(src), b = new Float32Array(w * h);
  const rad = Math.max(1, Math.round(r / 1.7));
  for (let pass = 0; pass < 3; pass++) {
    for (let y = 0; y < h; y++) {           // horizontal
      let sum = 0;
      const row = y * w;
      for (let x = -rad; x <= rad; x++) sum += a[row + Math.min(w - 1, Math.max(0, x))];
      for (let x = 0; x < w; x++) {
        b[row + x] = sum / (2 * rad + 1);
        sum += a[row + Math.min(w - 1, x + rad + 1)] - a[row + Math.max(0, x - rad)];
      }
    }
    for (let x = 0; x < w; x++) {           // vertical
      let sum = 0;
      for (let y = -rad; y <= rad; y++) sum += b[Math.min(h - 1, Math.max(0, y)) * w + x];
      for (let y = 0; y < h; y++) {
        a[y * w + x] = sum / (2 * rad + 1);
        sum += b[Math.min(h - 1, y + rad + 1) * w + x] - b[Math.max(0, y - rad) * w + x];
      }
    }
  }
  return a;
}

function bilinear(f: Float32Array, w: number, h: number, x: number, y: number) {
  const x0 = Math.max(0, Math.min(w - 1, Math.floor(x))), y0 = Math.max(0, Math.min(h - 1, Math.floor(y)));
  const x1 = Math.min(w - 1, x0 + 1), y1 = Math.min(h - 1, y0 + 1);
  const fx = Math.max(0, Math.min(1, x - x0)), fy = Math.max(0, Math.min(1, y - y0));
  const top = f[y0 * w + x0] * (1 - fx) + f[y0 * w + x1] * fx;
  const bot = f[y1 * w + x0] * (1 - fx) + f[y1 * w + x1] * fx;
  return top * (1 - fy) + bot * fy;
}

export type PosterOpts = {
  mix: { restaurant: number; coffee: number; bar: number };
  level: number;    // 0 Mild … 4 Reaper
};

/**
 * What each spice level looks like. Each step changes the whole card, not just the chili, so the jump is obvious:
 * peak is how hot the chili itself gets on the thermal ramp (0.42 a dull red ember … 1.1 white-hot all through),
 * room is how warm the card around it runs (black at Mild, glowing red at Reaper), glow is the halo it throws,
 * rise is the heat coming off the top, and haze is how much the air ripples.
 */
export const POSTER_LEVELS = [
  { peak: 0.42, room: 0.0, glow: 0.18, rise: 0.0, haze: 0.0008 },
  { peak: 0.58, room: 0.05, glow: 0.38, rise: 0.12, haze: 0.0016 },
  { peak: 0.72, room: 0.14, glow: 0.6, rise: 0.3, haze: 0.0026 },
  { peak: 0.88, room: 0.28, glow: 0.85, rise: 0.5, haze: 0.0036 },
  { peak: 1.14, room: 0.52, glow: 1.15, rise: 0.8, haze: 0.0048 },
] as const;

/** The poster artwork (artwork.png): 358 × 448 points. */
export function renderPoster(scale: number, o: PosterOpts, mask: Mask | null): Buffer {
  const W = Math.round(358 * scale), H = Math.round(448 * scale);
  const N = W * H;
  const L = POSTER_LEVELS[Math.max(0, Math.min(POSTER_LEVELS.length - 1, Math.round(o.level)))];

  // 1. The chili, as a heat source: the mark, scaled up smoothly, up top so the lower card stays dark for text.
  const src = new Float32Array(N);
  if (mask) {
    const mh = H * 0.4, mw = (mask.w * mh) / mask.h;
    const ox = (W - mw) / 2, oy = H * 0.31 - mh / 2;
    const m = Float32Array.from(mask.data, (v) => v / 255);
    for (let y = Math.max(0, Math.floor(oy)); y < Math.min(H, Math.ceil(oy + mh)); y++) {
      for (let x = Math.max(0, Math.floor(ox)); x < Math.min(W, Math.ceil(ox + mw)); x++) {
        src[y * W + x] = bilinear(m, mask.w, mask.h, ((x - ox) / mw) * mask.w - 0.5, ((y - oy) / mh) * mask.h - 0.5);
      }
    }
  }
  // Three scales: a crisp edge, a body that's hottest where the chili is thickest, and the glow it throws.
  const core = blur(src, W, H, W * 0.008);
  const body = blur(src, W, H, W * 0.04);
  const halo = blur(src, W, H, W * (0.08 + 0.02 * o.level));

  // 2. The room: warm patches where what you eat sits (restaurants left, coffee top right, bars right), which
  // only show once the room itself has warmed up.
  const total = o.mix.restaurant + o.mix.coffee + o.mix.bar;
  const mix = total > 0 ? o.mix : { restaurant: 0.6, coffee: 0.3, bar: 0.1 };
  const blobs = [
    { x: 0.1, y: 0.45, r: 0.3, w: mix.restaurant },
    { x: 0.92, y: 0.1, r: 0.26, w: mix.coffee },
    { x: 0.92, y: 0.55, r: 0.26, w: mix.bar },
  ].filter((b) => b.w > 0.04);

  const field = new Float32Array(N);
  for (let y = 0; y < H; y++) {
    const ty = y / H;
    for (let x = 0; x < W; x++) {
      const tx = x / W;
      const k = y * W + x;
      let f = Math.min(1.15, (0.35 * core[k] + 0.65 * body[k]) / 0.85) * L.peak + halo[k] * L.glow * 0.55;
      // Heat rising off the top of the chili: the glow, lifted and wavering, only in the air around it.
      const open = Math.max(0, 1 - body[k] * 1.6);
      for (let j = 1; j <= 3 && open > 0 && L.rise > 0; j++) {
        const lift = y + j * H * 0.055;
        if (lift >= H) break;
        const sway = Math.sin(ty * Math.PI * 2 * 5 + j * 1.9 + tx * 3) * W * 0.014 * j;
        f += bilinear(halo, W, H, x + sway, lift) * L.rise * 0.5 * Math.pow(0.6, j - 1) * open;
      }
      let room = 0.55;
      for (const b of blobs) {
        const dx = (tx - b.x) * (W / H), dy = ty - b.y;
        room += 0.7 * b.w * Math.exp(-(dx * dx + dy * dy) / (2 * b.r * b.r));
      }
      // The room is warmest around the chili and cooler towards the corners.
      const cx = (tx - 0.5) * (W / H), cy = ty - 0.32;
      room *= 0.55 + 0.45 * Math.exp(-(cx * cx + cy * cy) / 0.18);
      field[k] = f + room * L.room;
    }
  }

  // 3. Read it through the thermal camera, with a frozen heat-haze ripple that grows with your level.
  const amp = W * L.haze;
  const px = new Uint8Array(N * 3);
  for (let y = 0; y < H; y++) {
    const ty = y / H;
    // Keep the top (logo) and the bottom (Wallet's footer, code and fields) cooler so the text stays easy to read.
    const fade = 1 - 0.5 * Math.max(0, Math.min(1, (ty - 0.52) / 0.33)) - 0.12 * Math.max(0, 1 - ty / 0.1);
    for (let x = 0; x < W; x++) {
      const tx = x / W;
      const wob = Math.sin(ty * Math.PI * 2 * 6 + Math.sin(tx * Math.PI * 2 * 1.2) * 1.4) * amp;
      const t = bilinear(field, W, H, x + wob, y) * fade;
      const c = thermal(t);
      const grain = (hash(x, y) - 0.5) * 3.2;   // fine dither, so the gradients never band
      const i = (y * W + x) * 3;
      px[i] = Math.max(0, Math.min(255, c[0] + grain));
      px[i + 1] = Math.max(0, Math.min(255, c[1] + grain));
      px[i + 2] = Math.max(0, Math.min(255, c[2] + grain));
    }
  }
  return png(W, H, px);
}
