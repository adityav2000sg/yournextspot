// Chili card art: a twisted silk ribbon of light over a deep plate, per eating type.
// drawCard(canvas, spec, scale) draws a 358 x 448 pt poster at the given scale.

function hexRGB(h) { h = h.replace('#', ''); return [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16)); }
function mix(a, b, t) { return [0, 1, 2].map(i => a[i] + (b[i] - a[i]) * t); }
function ramp(stops, t) {
  t = Math.max(0, Math.min(1, t));
  const n = stops.length - 1, i = Math.min(n - 1, Math.floor(t * n));
  return mix(stops[i], stops[i + 1], t * n - i);
}
function rng(seed) { let s = seed >>> 0; return () => ((s = Math.imul(s ^ (s >>> 15), 2246822507) + 0x9e3779b9 >>> 0) / 4294967296); }
// Catmull-Rom through points (unit coords), sampled at s in [0,1].
function spline(P, s) {
  const n = P.length - 1, f = s * n, i = Math.min(n - 1, Math.floor(f)), t = f - i;
  const p0 = P[Math.max(0, i - 1)], p1 = P[i], p2 = P[i + 1], p3 = P[Math.min(n, i + 2)];
  const t2 = t * t, t3 = t2 * t;
  return [0, 1].map(k => 0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2 + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t3));
}

function drawCard(cv, spec0, scale = 2, opts = {}) {
  const W = (opts.w || 358) * scale, H = (opts.h || 448) * scale;
  const spec = Object.assign({}, spec0, opts.over || {});
  if (opts.arc) spec.arc = Object.assign({}, spec0.arc, opts.arc);
  cv.width = W; cv.height = H;
  const ctx = cv.getContext('2d');
  const light = !!spec.light;
  const R = rng(spec.seed || 7);

  // 1. The plate.
  const g = ctx.createLinearGradient(0, 0, W * 0.35, H);
  spec.base.forEach((c, i) => g.addColorStop(i / (spec.base.length - 1), c));
  ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);

  // 2. Soft light pools behind the ribbon.
  ctx.save();
  ctx.globalCompositeOperation = light ? 'source-over' : 'screen';
  for (const b of spec.pools || []) {
    const rg = ctx.createRadialGradient(b.x * W, b.y * H, 0, b.x * W, b.y * H, b.r * W);
    const [r, gg, bb] = hexRGB(b.c);
    rg.addColorStop(0, `rgba(${r},${gg},${bb},${b.a})`);
    rg.addColorStop(1, `rgba(${r},${gg},${bb},0)`);
    ctx.fillStyle = rg; ctx.fillRect(0, 0, W, H);
  }
  ctx.restore();

  // 2b. Engraving: a fine guilloche rosette around the C in the type's colour, like the line work on a banknote
  // or a metal card. Fills the dark plate without crowding the text (the floor below fades it out).
  if (opts.engrave) {
    const [r, gg, bb] = hexRGB(spec.engraveC || spec.front[1]);
    const a = spec.arc || { cx: 0.5, cy: 0.32 };
    const cx = a.cx * W, cy = a.cy * H;
    const u = scale * (opts.engraveScale || 1);
    ctx.save();
    ctx.lineWidth = 0.55 * scale;
    for (let i = 0; i < 64; i++) {
      const R0 = (28 + i * 4.6) * u;
      ctx.beginPath();
      for (let d = 0; d <= 720; d++) {
        const th = d * Math.PI / 360;
        const rr = R0 + 4.2 * u * Math.sin(14 * th + i * 0.42) + 2.4 * u * Math.sin(6 * th - i * 0.27);
        const x = cx + rr * Math.cos(th), y = cy + rr * Math.sin(th);
        d ? ctx.lineTo(x, y) : ctx.moveTo(x, y);
      }
      const k = Math.max(0, 1 - i / 64);
      ctx.strokeStyle = `rgba(${r},${gg},${bb},${(light ? 0.16 : 0.13) * (0.35 + 0.65 * k)})`;
      ctx.stroke();
    }
    ctx.restore();
  }

  // 3. The ribbon, on its own layer so it can glow.
  const layer = document.createElement('canvas'); layer.width = W; layer.height = H;
  const lc = layer.getContext('2d');
  lc.globalCompositeOperation = light ? 'source-over' : 'lighter';
  lc.lineCap = 'round';
  const front = spec.front.map(hexRGB), back = spec.back.map(hexRGB);
  const N = spec.lines || 320, S = 300;
  const width = (spec.width || 0.22) * W;
  const twists = spec.twists || 1.6, phase0 = spec.phase || 0.3;
  const pts = spec.path;
  const sample = [];
  for (let j = 0; j <= S; j++) {
    const s = j / S;
    const at = (u) => spec.arc ? arcAt(spec.arc, u, W, H) : spline(pts, u);
    const p = at(s), q = at(Math.min(1, s + 0.002)), o = at(Math.max(0, s - 0.002));
    let tx = (q[0] - o[0]) * W, ty = (q[1] - o[1]) * H; const tl = Math.hypot(tx, ty) || 1; tx /= tl; ty /= tl;
    const nx = -ty, ny = tx;
    const phi = phase0 + s * Math.PI * twists;
    const c = Math.cos(phi), sn = Math.sin(phi);
    const taper = spec.arc ? Math.pow(Math.sin(Math.PI * Math.min(1, Math.max(0, s * 0.92 + 0.04))), 0.55) : 1;
    const wv = width * taper * (0.8 + 0.2 * Math.sin(s * 5.1 + 1.3));
    sample.push({ x: p[0] * W, y: p[1] * H, nx, ny, tx, ty, c, sn, wv, s });
  }
  const alpha = spec.alpha || (light ? 0.1 : 0.11);
  for (let i = 0; i < N; i++) {
    const t = i / (N - 1) - 0.5; // across the ribbon
    const rim = Math.pow(Math.abs(t) * 2, 6);
    for (let j = 0; j < S; j++) {
      const A = sample[j], B = sample[j + 1];
      const x0 = A.x + A.nx * A.wv * A.c * t + A.tx * A.wv * 0.12 * A.sn * t;
      const y0 = A.y + A.ny * A.wv * A.c * t + A.ty * A.wv * 0.12 * A.sn * t;
      const x1 = B.x + B.nx * B.wv * B.c * t + B.tx * B.wv * 0.12 * B.sn * t;
      const y1 = B.y + B.ny * B.wv * B.c * t + B.ty * B.wv * 0.12 * B.sn * t;
      const facing = A.c >= 0;
      const pal = facing ? front : back;
      let col = ramp(pal, A.s);
      // Silk sheen: bright where the ribbon turns edge-on, plus a moving highlight band.
      const edgeOn = 1 - Math.abs(A.c);
      const sheen = Math.exp(-Math.pow((A.s * 3.2 + t * 0.9) % 1 - 0.5, 2) / 0.012) * 0.55;
      let k = 0.55 + 0.9 * Math.pow(edgeOn, 3) + sheen + rim * 0.6;
      if (light) {
        col = mix(col, [255, 255, 255], Math.min(0.85, Math.pow(edgeOn, 3) * 0.8 + sheen * 0.6));
        lc.strokeStyle = `rgba(${col[0] | 0},${col[1] | 0},${col[2] | 0},${alpha})`;
      } else {
        col = col.map(v => Math.min(255, v * k));
        lc.strokeStyle = `rgba(${col[0] | 0},${col[1] | 0},${col[2] | 0},${alpha * (0.7 + 0.6 * edgeOn)})`;
      }
      lc.lineWidth = (spec.lw || 1.1) * scale;
      lc.beginPath(); lc.moveTo(x0, y0); lc.lineTo(x1, y1); lc.stroke();
    }
  }
  // Glow: the ribbon blurred underneath, then the ribbon itself.
  ctx.save();
  if (!light) {
    ctx.globalCompositeOperation = 'screen';
    ctx.filter = `blur(${28 * scale}px)`; ctx.globalAlpha = spec.glow ?? 0.9; ctx.drawImage(layer, 0, 0);
    ctx.filter = `blur(${8 * scale}px)`; ctx.globalAlpha = (spec.glow ?? 0.9) * 0.6; ctx.drawImage(layer, 0, 0);
    ctx.filter = 'none'; ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'lighter';
  } else {
    ctx.filter = `blur(${16 * scale}px)`; ctx.globalAlpha = 0.35; ctx.globalCompositeOperation = 'multiply'; ctx.drawImage(layer, 0, 6 * scale);
    ctx.filter = 'none'; ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'source-over';
  }
  ctx.drawImage(layer, 0, 0);
  ctx.restore();

  // 4. A broad diagonal sheen, like light across metal.
  const sh = ctx.createLinearGradient(0, 0, W, H);
  sh.addColorStop(0, 'rgba(255,255,255,0)'); sh.addColorStop(0.32, `rgba(255,255,255,${light ? 0.22 : 0.07})`);
  sh.addColorStop(0.42, 'rgba(255,255,255,0)'); sh.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.fillStyle = sh; ctx.fillRect(0, 0, W, H);

  // 5. A calm floor for the code and the name.
  if (opts.floor !== false) {
    const fl = ctx.createLinearGradient(0, H * 0.55, 0, H);
    const f = hexRGB(spec.floor || spec.base[spec.base.length - 1]);
    fl.addColorStop(0, `rgba(${f[0]},${f[1]},${f[2]},0)`); fl.addColorStop(1, `rgba(${f[0]},${f[1]},${f[2]},${spec.floorA ?? 0.85})`);
    ctx.fillStyle = fl; ctx.fillRect(0, H * 0.55, W, H * 0.45);
  }

  // 6. The Chili logo, top left, for mockups only: the Wallet poster has its own primaryLogo slot.
  if (opts.logo) {
    const lh = 30 * scale, lw = lh * opts.logo.width / opts.logo.height;
    ctx.drawImage(opts.logo, 16 * scale, 16 * scale, lw, lh);
  }

  // 7. Grain.
  const img = ctx.getImageData(0, 0, W, H), d = img.data;
  const gr = opts.grain === false ? 0 : (light ? 5 : 7);
  for (let i = 0; i < d.length; i += 4) { const n = (R() - 0.5) * gr; d[i] += n; d[i + 1] += n; d[i + 2] += n; }
  ctx.putImageData(img, 0, 0);
}

// The Chili C: an open arc that curls a little tighter as it goes, like the mark.
function arcAt(a, s, W, H) {
  const ang = (a.a0 + (a.a1 - a.a0) * s) * Math.PI / 180;
  const r = a.r * (1 - (a.curl ?? 0.15) * s);
  return [a.cx + r * Math.cos(ang), a.cy + r * Math.sin(ang) * W / H];
}
