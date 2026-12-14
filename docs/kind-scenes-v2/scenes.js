// Chili kind scenes: rigged 2D characters drawn on a canvas, driven by a time t (seconds).
// One scene = 1200 x 500 logical px. Counter top at y = 380.
(function () {
  const TAU = Math.PI * 2;
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  const lerp = (a, b, t) => a + (b - a) * t;
  const seg = (t, a, b) => clamp((t - a) / (b - a), 0, 1);
  const eio = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2); // ease in-out cubic
  const eout = (x) => 1 - Math.pow(1 - x, 3);
  const ein = (x) => x * x * x;
  const P = (x, y) => ({ x, y });
  const add = (a, b) => P(a.x + b.x, a.y + b.y);
  const lp = (a, b, t) => P(lerp(a.x, b.x, t), lerp(a.y, b.y, t));
  const rot = (p, c, ang) => { const s = Math.sin(ang), co = Math.cos(ang); const dx = p.x - c.x, dy = p.y - c.y; return P(c.x + dx * co - dy * s, c.y + dx * s + dy * co); };
  // Smooth value noise
  const hash = (n) => { const s = Math.sin(n * 127.1 + 311.7) * 43758.5453; return s - Math.floor(s); };
  const noise = (x) => { const i = Math.floor(x), f = x - i; const u = f * f * (3 - 2 * f); return lerp(hash(i), hash(i + 1), u) * 2 - 1; };
  const COUNTER = 380;

  // ---------- palettes ----------
  const THEME = {
    dark: {
      bg0: '#1B0D0A', bg1: '#2A130F', glow: 'rgba(255,150,80,0.16)', prop: '#34191300', propA: 'rgba(255,220,190,0.07)', propB: 'rgba(255,220,190,0.12)',
      ctop: '#4A271D', cedge: 'rgba(255,200,160,0.22)', cfront: '#25110D', cfront2: '#1A0B08', shadow: 'rgba(0,0,0,0.35)', fireBlend: 'lighter', outline: null, glass: 'rgba(255,255,255,0.8)', glassFill: 'rgba(255,255,255,0.06)',
    },
    light: {
      bg0: '#FBF3EA', bg1: '#F1E2D2', glow: 'rgba(255,170,90,0.18)', propA: 'rgba(90,45,25,0.07)', propB: 'rgba(90,45,25,0.12)',
      ctop: '#E3CBB4', cedge: 'rgba(255,255,255,0.7)', cfront: '#E8D5C2', cfront2: '#DDC4AB', shadow: 'rgba(80,40,20,0.18)', fireBlend: 'source-over', outline: 'rgba(110,70,45,0.28)', glass: 'rgba(120,90,70,0.65)', glassFill: 'rgba(255,255,255,0.35)',
    },
  };

  // ---------- primitives ----------
  function capsule(ctx, a, b, w1, w2, fill) {
    const ang = Math.atan2(b.y - a.y, b.x - a.x), n = ang + Math.PI / 2;
    ctx.beginPath();
    ctx.moveTo(a.x + Math.cos(n) * w1 / 2, a.y + Math.sin(n) * w1 / 2);
    ctx.lineTo(b.x + Math.cos(n) * w2 / 2, b.y + Math.sin(n) * w2 / 2);
    ctx.arc(b.x, b.y, w2 / 2, n, n + Math.PI, true);
    ctx.lineTo(a.x - Math.cos(n) * w1 / 2, a.y - Math.sin(n) * w1 / 2);
    ctx.arc(a.x, a.y, w1 / 2, n + Math.PI, n, true);
    ctx.closePath(); ctx.fillStyle = fill; ctx.fill();
  }
  function ik(S, T, l1, l2, bend) {
    let dx = T.x - S.x, dy = T.y - S.y; let d = Math.hypot(dx, dy);
    const maxd = l1 + l2 - 0.5; if (d > maxd) { const k = maxd / d; T = P(S.x + dx * k, S.y + dy * k); dx *= k; dy *= k; d = maxd; }
    const a = Math.acos(clamp((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d), -1, 1));
    const th = Math.atan2(dy, dx) + bend * a;
    return { E: P(S.x + Math.cos(th) * l1, S.y + Math.sin(th) * l1), T };
  }
  function hand(ctx, at, dir, skin, shade, grip) {
    ctx.save(); ctx.translate(at.x, at.y); ctx.rotate(dir);
    ctx.beginPath(); ctx.ellipse(4, 0, 15, 11.5, 0, 0, TAU); ctx.fillStyle = skin; ctx.fill();
    // knuckle line + thumb
    ctx.beginPath(); ctx.ellipse(grip ? 8 : 12, grip ? -9 : -8, 6.5, 4.2, -0.5, 0, TAU); ctx.fillStyle = skin; ctx.fill();
    ctx.strokeStyle = shade; ctx.lineWidth = 1.6; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(12, -4); ctx.quadraticCurveTo(17, 1, 12, 7); ctx.stroke();
    ctx.restore();
  }

  // ---------- person ----------
  // o: {x, lean, headTilt, look, skin, shade, top, topShade, lower (forearm sleeve or null), outfit, hair, style, front, back, frontGrip, backGrip}
  function person(ctx, o, drawHeld) {
    const pivot = P(o.x, 400);
    const L = (lx, ly) => rot(P(o.x + lx, 400 + ly), pivot, o.lean);
    const shF = L(30, -150), shB = L(-16, -153);
    const l1 = 98, l2 = 90;
    // back arm (behind torso)
    const B = ik(shB, o.back, l1, l2, o.backBend ?? 1);
    capsule(ctx, shB, B.E, 30, 25, o.topShade);
    capsule(ctx, B.E, B.T, 24, 19, o.lower ? o.lowerShade : o.skinShade);
    hand(ctx, B.T, Math.atan2(B.T.y - B.E.y, B.T.x - B.E.x), o.skinShade, 'rgba(0,0,0,0.25)', o.backGrip);

    // torso (local, rotated)
    ctx.save(); ctx.translate(pivot.x, pivot.y); ctx.rotate(o.lean);
    const g = ctx.createLinearGradient(-60, 0, 60, 0);
    g.addColorStop(0, o.topShade); g.addColorStop(0.55, o.top); g.addColorStop(1, o.topLit || o.top);
    ctx.beginPath();
    ctx.moveTo(-50, 20); ctx.bezierCurveTo(-58, -60, -60, -120, -46, -152);
    ctx.bezierCurveTo(-38, -170, -14, -176, 8, -175);
    ctx.bezierCurveTo(30, -174, 46, -166, 50, -146);
    ctx.bezierCurveTo(58, -110, 56, -50, 48, 20); ctx.closePath();
    ctx.fillStyle = g; ctx.fill();
    if (o.outline) { ctx.strokeStyle = o.outline; ctx.lineWidth = 2; ctx.stroke(); }
    // outfit details
    if (o.style === 'cook') {
      ctx.fillStyle = o.topShade;
      for (let i = 0; i < 3; i++) { for (const bx of [10, 32]) { ctx.beginPath(); ctx.arc(bx, -120 + i * 34, 3.6, 0, TAU); ctx.fill(); } }
      ctx.strokeStyle = o.topShade; ctx.lineWidth = 2; ctx.beginPath(); ctx.moveTo(-2, -165); ctx.bezierCurveTo(14, -140, 30, -150, 44, -158); ctx.stroke();
    } else if (o.style === 'barista') {
      // apron bib + strap
      ctx.fillStyle = o.accent; ctx.beginPath(); ctx.moveTo(-6, 20); ctx.lineTo(-2, -112); ctx.quadraticCurveTo(22, -118, 46, -112); ctx.lineTo(50, 20); ctx.closePath(); ctx.fill();
      ctx.strokeStyle = o.accent; ctx.lineWidth = 5; ctx.beginPath(); ctx.moveTo(0, -110); ctx.quadraticCurveTo(-8, -150, 4, -172); ctx.stroke();
      ctx.fillStyle = 'rgba(255,255,255,0.12)'; ctx.fillRect(12, -70, 22, 18); // pocket
    } else if (o.style === 'bartender') {
      // vest over shirt with a V and buttons
      ctx.fillStyle = o.accent; ctx.beginPath(); ctx.moveTo(-50, 20); ctx.bezierCurveTo(-58, -60, -60, -120, -46, -150); ctx.lineTo(-20, -160); ctx.lineTo(18, -96); ctx.lineTo(40, -160); ctx.bezierCurveTo(52, -140, 56, -80, 48, 20); ctx.closePath(); ctx.fill();
      ctx.fillStyle = 'rgba(255,255,255,0.35)'; for (let i = 0; i < 3; i++) { ctx.beginPath(); ctx.arc(24, -80 + i * 28, 2.8, 0, TAU); ctx.fill(); }
      ctx.strokeStyle = 'rgba(255,255,255,0.10)'; ctx.lineWidth = 2; ctx.beginPath(); ctx.moveTo(-40, -150); ctx.bezierCurveTo(-50, -80, -48, -30, -44, 20); ctx.stroke();
    }
    // neck
    ctx.fillStyle = o.skinShade; ctx.beginPath(); ctx.roundRect(-6, -196, 26, 30, 8); ctx.fill();
    if (o.style === 'cook') { // neckerchief
      ctx.fillStyle = o.accent; ctx.beginPath(); ctx.moveTo(-10, -176); ctx.quadraticCurveTo(10, -166, 30, -176); ctx.lineTo(24, -160); ctx.quadraticCurveTo(14, -150, 8, -142); ctx.quadraticCurveTo(0, -152, -6, -162); ctx.closePath(); ctx.fill();
    }
    if (o.style === 'bartender') { // collar
      ctx.fillStyle = o.top; ctx.beginPath(); ctx.moveTo(-10, -172); ctx.lineTo(8, -160); ctx.lineTo(26, -172); ctx.lineTo(22, -178); ctx.lineTo(-6, -178); ctx.closePath(); ctx.fill();
    }
    // head
    ctx.save(); ctx.translate(8, -196); ctx.rotate(o.headTilt || 0);
    const hx = 6, hy = -34;
    // ear behind
    ctx.fillStyle = o.skinShade; ctx.beginPath(); ctx.ellipse(hx - 12, hy + 4, 7, 10, 0, 0, TAU); ctx.fill();
    // skull + jaw
    ctx.fillStyle = o.skin; ctx.beginPath();
    ctx.moveTo(hx - 26, hy + 8);
    ctx.bezierCurveTo(hx - 30, hy - 30, hx + 4, hy - 44, hx + 22, hy - 30);
    ctx.bezierCurveTo(hx + 32, hy - 20, hx + 32, hy - 8, hx + 33, hy - 2);
    ctx.lineTo(hx + 40, hy + 9); ctx.quadraticCurveTo(hx + 41, hy + 12, hx + 34, hy + 13); // nose
    ctx.bezierCurveTo(hx + 34, hy + 22, hx + 30, hy + 30, hx + 22, hy + 34); // mouth to chin
    ctx.bezierCurveTo(hx + 10, hy + 38, hx - 4, hy + 34, hx - 12, hy + 26);
    ctx.bezierCurveTo(hx - 20, hy + 22, hx - 25, hy + 16, hx - 26, hy + 8); ctx.closePath(); ctx.fill();
    // ear front
    ctx.fillStyle = o.skin; ctx.beginPath(); ctx.ellipse(hx - 10, hy + 4, 6, 9, 0.1, 0, TAU); ctx.fill();
    ctx.strokeStyle = o.skinShade; ctx.lineWidth = 1.6; ctx.beginPath(); ctx.arc(hx - 10, hy + 4, 3.5, -1.2, 1.4); ctx.stroke();
    // eye, brow, mouth
    const blink = o.blink ? 0.15 : 1;
    ctx.fillStyle = '#24140F'; ctx.beginPath(); ctx.ellipse(hx + 22, hy - 1, 2.6, 3.4 * blink, 0, 0, TAU); ctx.fill();
    ctx.strokeStyle = o.hair; ctx.lineWidth = 3; ctx.lineCap = 'round'; ctx.beginPath(); ctx.moveTo(hx + 15, hy - 11); ctx.quadraticCurveTo(hx + 22, hy - 14, hx + 29, hy - 11); ctx.stroke();
    ctx.strokeStyle = o.skinShade; ctx.lineWidth = 2; ctx.beginPath(); ctx.moveTo(hx + 26, hy + 21); ctx.quadraticCurveTo(hx + 30, hy + 22, hx + 32, hy + 19); ctx.stroke();
    // hair / cap
    ctx.fillStyle = o.hair;
    if (o.style === 'cook') {
      ctx.beginPath(); ctx.moveTo(hx - 28, hy + 2); ctx.bezierCurveTo(hx - 32, hy - 34, hx + 6, hy - 50, hx + 30, hy - 26); ctx.lineTo(hx + 28, hy - 16); ctx.bezierCurveTo(hx + 8, hy - 24, hx - 12, hy - 18, hx - 20, hy + 6); ctx.closePath(); ctx.fill();
      ctx.fillStyle = 'rgba(255,255,255,0.10)'; ctx.fillRect(hx - 20, hy - 26, 40, 3);
    } else if (o.style === 'barista') {
      ctx.beginPath(); ctx.arc(hx - 24, hy - 26, 13, 0, TAU); ctx.fill(); // bun
      ctx.beginPath(); ctx.moveTo(hx - 28, hy + 14); ctx.bezierCurveTo(hx - 34, hy - 30, hx + 6, hy - 48, hx + 30, hy - 24); ctx.bezierCurveTo(hx + 22, hy - 18, hx + 8, hy - 22, hx - 2, hy - 18); ctx.bezierCurveTo(hx - 14, hy - 10, hx - 16, hy, hx - 18, hy + 16); ctx.closePath(); ctx.fill();
    } else {
      ctx.beginPath(); ctx.moveTo(hx - 27, hy + 6); ctx.bezierCurveTo(hx - 32, hy - 36, hx + 10, hy - 50, hx + 31, hy - 22); ctx.bezierCurveTo(hx + 18, hy - 26, hx + 2, hy - 22, hx - 8, hy - 14); ctx.bezierCurveTo(hx - 14, hy - 6, hx - 16, hy + 2, hx - 18, hy + 10); ctx.closePath(); ctx.fill();
      // trimmed beard along the jaw
      ctx.beginPath(); ctx.moveTo(hx - 12, hy + 14); ctx.bezierCurveTo(hx - 4, hy + 30, hx + 14, hy + 40, hx + 26, hy + 33); ctx.bezierCurveTo(hx + 32, hy + 28, hx + 33, hy + 22, hx + 31, hy + 20); ctx.bezierCurveTo(hx + 24, hy + 26, hx + 12, hy + 28, hx + 2, hy + 20); ctx.closePath(); ctx.globalAlpha = 0.9; ctx.fill(); ctx.globalAlpha = 1;
    }
    ctx.restore();
    ctx.restore();

    // front arm
    const F = ik(shF, o.front, l1, l2, o.frontBend ?? 1);
    capsule(ctx, shF, F.E, 31, 26, o.top);
    capsule(ctx, F.E, F.T, 25, 20, o.lower || o.skin);
    if (o.lower && o.cuff) capsule(ctx, lp(F.E, F.T, 0.8), lp(F.E, F.T, 0.86), 22, 21, o.cuff);
    if (drawHeld) drawHeld(F);
    hand(ctx, F.T, Math.atan2(F.T.y - F.E.y, F.T.x - F.E.x), o.skin, o.skinShade, o.frontGrip);
    return { F, B };
  }

  // ---------- stage ----------
  function stage(ctx, th, w, h, light) {
    const g = ctx.createLinearGradient(0, 0, 0, h); g.addColorStop(0, th.bg1); g.addColorStop(1, th.bg0);
    ctx.fillStyle = g; ctx.fillRect(0, 0, w, h);
    const r = ctx.createRadialGradient(light.x, light.y, 10, light.x, light.y, 520);
    r.addColorStop(0, th.glow); r.addColorStop(1, 'rgba(0,0,0,0)'); ctx.fillStyle = r; ctx.fillRect(0, 0, w, h);
  }
  function counter(ctx, th, w, h) {
    ctx.fillStyle = th.cfront; ctx.fillRect(0, COUNTER + 12, w, h - COUNTER);
    const g = ctx.createLinearGradient(0, COUNTER + 12, 0, h); g.addColorStop(0, th.cfront); g.addColorStop(1, th.cfront2); ctx.fillStyle = g; ctx.fillRect(0, COUNTER + 12, w, h - COUNTER);
    ctx.fillStyle = th.ctop; ctx.fillRect(0, COUNTER, w, 14);
    ctx.fillStyle = th.cedge; ctx.fillRect(0, COUNTER, w, 2);
  }
  function softShadow(ctx, th, x, y, rx) { ctx.save(); ctx.fillStyle = th.shadow; ctx.filter = 'blur(6px)'; ctx.beginPath(); ctx.ellipse(x, y, rx, 6, 0, 0, TAU); ctx.fill(); ctx.restore(); }

  function flame(ctx, th, x, y, size, t, seed) {
    ctx.save(); ctx.globalCompositeOperation = th.fireBlend;
    const tongues = 6;
    for (let i = 0; i < tongues; i++) {
      const off = (i - (tongues - 1) / 2) * 9 * (0.6 + size * 0.4);
      const hgt = size * (34 + 26 * (0.5 + 0.5 * noise(t * 7 + i * 3.1 + seed))) * (1 - Math.abs(off) / 70);
      const sway = noise(t * 5 + i * 1.7 + seed) * 8 * size;
      const wdt = 12 * (0.7 + size * 0.3);
      const gr = ctx.createLinearGradient(x, y, x, y - hgt);
      gr.addColorStop(0, 'rgba(255,240,170,0.95)'); gr.addColorStop(0.35, 'rgba(255,170,60,0.9)'); gr.addColorStop(0.8, 'rgba(229,67,45,0.55)'); gr.addColorStop(1, 'rgba(229,67,45,0)');
      ctx.fillStyle = gr; ctx.beginPath();
      ctx.moveTo(x + off - wdt, y);
      ctx.bezierCurveTo(x + off - wdt, y - hgt * 0.45, x + off + sway - 2, y - hgt * 0.7, x + off + sway, y - hgt);
      ctx.bezierCurveTo(x + off + sway + 2, y - hgt * 0.7, x + off + wdt, y - hgt * 0.45, x + off + wdt, y);
      ctx.closePath(); ctx.fill();
    }
    if (th.fireBlend === 'lighter') { const R = 130 * size; const r = ctx.createRadialGradient(x, y - 10, 2, x, y - 10, R); r.addColorStop(0, 'rgba(255,140,60,0.26)'); r.addColorStop(1, 'rgba(255,140,60,0)'); ctx.fillStyle = r; ctx.beginPath(); ctx.arc(x, y - 10, R, 0, TAU); ctx.fill(); }
    ctx.restore();
  }
  function steam(ctx, x, y, t, n, strength, light) {
    ctx.save();
    for (let i = 0; i < n; i++) {
      const life = ((t * 0.55 + i / n) % 1);
      const px = x + noise(i * 13.7 + t * 0.9) * 10 + Math.sin(life * 5 + i) * 9 * life;
      const py = y - life * 110;
      const rad = 6 + life * 18;
      const a = Math.sin(Math.PI * life) * 0.22 * strength;
      const g = ctx.createRadialGradient(px, py, 0, px, py, rad);
      const c = light ? '150,120,100' : '255,240,225';
      g.addColorStop(0, `rgba(${c},${a})`); g.addColorStop(1, `rgba(${c},0)`);
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(px, py, rad, 0, TAU); ctx.fill();
    }
    ctx.restore();
  }
  function customerArm(ctx, handAt, sleeve, skin, shade, grip) {
    const elbow = P(handAt.x + 160, handAt.y + 26);
    const shoulder = P(handAt.x + 360, handAt.y + 6);
    capsule(ctx, shoulder, elbow, 40, 34, sleeve);
    capsule(ctx, lp(elbow, handAt, 0.0), lp(elbow, handAt, 0.35), 34, 30, sleeve);
    capsule(ctx, lp(elbow, handAt, 0.33), handAt, 24, 20, skin);
    hand(ctx, handAt, Math.atan2(handAt.y - elbow.y, handAt.x - elbow.x), skin, shade, grip);
  }

  // ---------- RESTAURANT: the cook and the wok ----------
  const COOK = { x: 360, skin: '#8B5A3C', skinShade: '#6E4530', top: '#F3E8DA', topShade: '#CDBBA6', topLit: '#FFF8EE', lower: '#F3E8DA', lowerShade: '#CDBBA6', cuff: '#E6D6C3', accent: '#C21E2B', hair: '#231612', style: 'cook' };
  function tossPose(t, start, k) {
    // returns {dx, dy, ang, airborne(0..1 or -1), lift}
    const t1 = start, back = t1 + 0.28, flick = back + 0.14, catchT = flick + 0.5, settle = catchT + 0.25;
    let dx = 0, dy = 0, ang = 0;
    if (t < t1 || t > settle) return { dx, dy, ang, air: -1 };
    if (t < back) { const e = eio(seg(t, t1, back)); dx = -22 * e * k; dy = 4 * e; ang = -0.10 * e * k; }
    else if (t < flick) { const e = eout(seg(t, back, flick)); dx = lerp(-22 * k, 18 * k, e); dy = lerp(4, -20 * k, e); ang = lerp(-0.10 * k, 0.24 * k, e); }
    else if (t < catchT) { const e = eio(seg(t, flick, catchT)); dx = lerp(18 * k, 2, e); dy = lerp(-20 * k, -8 * k, e); ang = lerp(0.24 * k, 0.02, e); }
    else { const s = seg(t, catchT, settle); dx = lerp(2, 0, eio(s)); dy = lerp(-8 * k, 0, eio(s)) + Math.sin(s * Math.PI) * 4 * k; ang = lerp(0.02, 0, s); }
    const air = t >= flick - 0.06 && t <= catchT ? seg(t, flick - 0.06, catchT) : -1;
    return { dx, dy, ang, air };
  }
  function restaurant(ctx, th, t, w, h) {
    const L = 4; t = t % L;
    stage(ctx, th, w, h, P(700, 260));
    // back wall: hood, ticket rail, hanging pans, shelf with plates
    ctx.fillStyle = th.propA; ctx.beginPath(); ctx.moveTo(560, 0); ctx.lineTo(880, 0); ctx.lineTo(930, 120); ctx.lineTo(510, 120); ctx.closePath(); ctx.fill();
    ctx.fillStyle = th.propB; ctx.fillRect(500, 116, 440, 8);
    ctx.fillStyle = th.propB; ctx.fillRect(60, 170, 220, 5); // ticket rail
    for (let i = 0; i < 3; i++) { ctx.fillStyle = th.propA; ctx.fillRect(80 + i * 62, 175, 42, 58 + (i % 2) * 10); }
    for (let i = 0; i < 2; i++) { const cx = 1010 + i * 90; ctx.strokeStyle = th.propB; ctx.lineWidth = 4; ctx.beginPath(); ctx.moveTo(cx, 60); ctx.lineTo(cx, 120 + i * 14); ctx.stroke(); ctx.fillStyle = th.propA; ctx.beginPath(); ctx.arc(cx, 160 + i * 14, 34 - i * 6, 0, TAU); ctx.fill(); }
    ctx.fillStyle = th.propA; ctx.fillRect(1000, 300, 160, 6); for (let i = 0; i < 4; i++) { ctx.beginPath(); ctx.ellipse(1080, 296 - i * 7, 60, 7, 0, 0, TAU); ctx.fill(); }

    const sx = 700;
    ctx.fillStyle = th === THEME.dark ? '#2B1813' : '#BFA085'; ctx.beginPath(); ctx.roundRect(sx - 120, COUNTER - 26, 240, 30, 6); ctx.fill();
    ctx.fillStyle = th === THEME.dark ? '#1A0E0B' : '#8E705A'; ctx.fillRect(sx - 70, COUNTER - 30, 140, 6);

    // toss timing: two tosses per loop
    const A = tossPose(t, 0.7, 1.0), B = tossPose(t, 2.55, 0.72);
    const pose = A.air !== -1 || t < 2.2 ? A : B; const tp = (t >= 2.4) ? B : A;
    const sizzle = Math.sin(t * 46) * 1.4 * (tp.air === -1 ? 1 : 0);
    const pan = { x: sx - 10 + tp.dx + sizzle, y: COUNTER - 56 + tp.dy, ang: tp.ang };
    const lift = clamp(-(tp.dy) / 20, 0, 1);
    // flame under the wok: flares when the wok lifts and oil catches
    const flare = 0.85 + 0.9 * lift + 0.4 * Math.max(0, Math.sin(Math.PI * clamp((t - 1.05) / 0.5, 0, 1))) + 0.3 * Math.max(0, Math.sin(Math.PI * clamp((t - 2.9) / 0.45, 0, 1)));

    // food pieces
    const pieces = [
      { c: '#F28C5B', s: 9, ox: -26, h: 105, sp: 3.2 }, { c: '#D7263D', s: 6, ox: -8, h: 122, sp: -4.1 }, { c: '#8CC63F', s: 7, ox: 8, h: 98, sp: 5.0 },
      { c: '#F2C14E', s: 8, ox: 22, h: 112, sp: -2.6 }, { c: '#6FA80F', s: 5, ox: -16, h: 132, sp: 6.3 }, { c: '#F28C5B', s: 8, ox: 30, h: 92, sp: 2.2 },
    ];
    const rimL = rot(P(pan.x - 58, pan.y - 4), P(pan.x, pan.y), pan.ang), rimR = rot(P(pan.x + 58, pan.y - 4), P(pan.x, pan.y), pan.ang);
    const handle = rot(P(pan.x - 150, pan.y - 16), P(pan.x, pan.y), pan.ang);
    function drawPan() {
      ctx.save(); ctx.translate(pan.x, pan.y); ctx.rotate(pan.ang);
      // handle
      ctx.strokeStyle = th === THEME.dark ? '#3A2A24' : '#4A362D'; ctx.lineWidth = 9; ctx.lineCap = 'round'; ctx.beginPath(); ctx.moveTo(-56, -6); ctx.lineTo(-150, -16); ctx.stroke();
      // bowl
      const g = ctx.createLinearGradient(-60, -4, 60, 26); g.addColorStop(0, '#2E2522'); g.addColorStop(0.6, '#4B3C36'); g.addColorStop(1, '#6A5750');
      ctx.fillStyle = g; ctx.beginPath(); ctx.moveTo(-62, -6); ctx.bezierCurveTo(-52, 30, 52, 30, 62, -6); ctx.closePath(); ctx.fill();
      ctx.strokeStyle = 'rgba(255,220,200,0.45)'; ctx.lineWidth = 2.5; ctx.beginPath(); ctx.moveTo(-62, -6); ctx.lineTo(62, -6); ctx.stroke();
      ctx.restore();
    }
    // people first (cook behind the counter, wok in front of him)
    const lean = 0.05 + 0.06 * clamp(-tp.ang * 2 + (tp.dx > 0 ? tp.dx / 40 : 0), -0.4, 1);
    const blink = (t % 2.6) > 2.5;
    const who = person(ctx, { ...COOK, outline: th.outline, lean, headTilt: 0.06 + lift * 0.05, front: handle, frontGrip: true, back: P(COOK.x + 118, COUNTER - 12 + Math.sin(t * 2) * 1.5), backGrip: false, blink }, null);
    counter(ctx, th, w, h);
    ctx.fillStyle = th === THEME.dark ? '#2B1813' : '#BFA085'; ctx.beginPath(); ctx.roundRect(sx - 120, COUNTER - 26, 240, 30, 6); ctx.fill();
    ctx.fillStyle = th === THEME.dark ? '#1A0E0B' : '#8E705A'; ctx.fillRect(sx - 70, COUNTER - 30, 140, 6);
    hand(ctx, who.B.T, Math.atan2(who.B.T.y - who.B.E.y, who.B.T.x - who.B.E.x), COOK.skinShade, 'rgba(0,0,0,0.25)', false);
    flame(ctx, th, sx - 10, COUNTER - 30, flare, t, 1);
    drawPan();
    // re-draw hand on the handle so it grips over it
    hand(ctx, handle, pan.ang + 0.1, COOK.skin, COOK.skinShade, true);
    // pieces: in the wok, or in the air on a ballistic arc
    for (const [i, p] of pieces.entries()) {
      let pos, a;
      const air = tp.air;
      if (air >= 0) {
        const s = clamp((air - i * 0.025) / (1 - 0.15), 0, 1);
        const k = t >= 2.4 ? 0.7 : 1;
        const base = rot(P(pan.x + p.ox, pan.y + 2), P(pan.x, pan.y), pan.ang);
        pos = P(base.x + Math.sin(s * Math.PI) * 6 * Math.sign(p.ox || 1), base.y - 4 * p.h * k * s * (1 - s));
        a = p.sp * s * 2;
      } else {
        const j = Math.sin(t * 40 + i * 2) * 1.5;
        pos = rot(P(pan.x + p.ox * 0.9, pan.y + 4 + j), P(pan.x, pan.y), pan.ang); a = i;
      }
      ctx.save(); ctx.translate(pos.x, pos.y); ctx.rotate(a); ctx.fillStyle = p.c;
      ctx.beginPath(); ctx.ellipse(0, 0, p.s * 1.25, p.s * 0.75, 0, 0, TAU); ctx.fill(); ctx.restore();
    }
    // the wok's front lip in front of the food
    ctx.save(); ctx.translate(pan.x, pan.y); ctx.rotate(pan.ang);
    const g2 = ctx.createLinearGradient(-60, 0, 60, 26); g2.addColorStop(0, '#2B221F'); g2.addColorStop(1, '#5C4A43');
    ctx.fillStyle = g2; ctx.beginPath(); ctx.moveTo(-62, 2); ctx.bezierCurveTo(-52, 30, 52, 30, 62, 2); ctx.bezierCurveTo(40, 14, -40, 14, -62, 2); ctx.fill(); ctx.restore();
    steam(ctx, pan.x + 10, pan.y - 12, t, 9, 0.8 + lift, th !== THEME.dark);
  }

  // ---------- CAFE: the barista and the espresso machine ----------
  const BAR = { x: 520, skin: '#C98E6A', skinShade: '#A9714F', top: '#EFE6DA', topShade: '#C9BBA9', topLit: '#FFFAF2', lower: null, accent: '#9A5B1E', hair: '#3A2216', style: 'barista' };
  const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
  function drawCup(ctx, c) {
    if (!c || !c.show) return;
    const x = c.x, y = c.y;
    ctx.fillStyle = 'rgba(0,0,0,0.18)'; ctx.beginPath(); ctx.ellipse(x, y + 1, 22, 3.5, 0, 0, TAU); ctx.fill();
    ctx.fillStyle = '#F6F0E8'; ctx.beginPath(); ctx.moveTo(x - 24, y - 44); ctx.lineTo(x + 24, y - 44); ctx.bezierCurveTo(x + 22, y - 6, x + 16, y, x, y); ctx.bezierCurveTo(x - 16, y, x - 22, y - 6, x - 24, y - 44); ctx.fill();
    ctx.strokeStyle = '#F6F0E8'; ctx.lineWidth = 5; ctx.beginPath(); ctx.arc(x + 25, y - 26, 9, -1.3, 1.3); ctx.stroke();
    ctx.fillStyle = 'rgba(120,90,70,0.18)'; ctx.beginPath(); ctx.moveTo(x + 6, y - 44); ctx.lineTo(x + 24, y - 44); ctx.bezierCurveTo(x + 22, y - 6, x + 16, y, x + 4, y); ctx.closePath(); ctx.fill();
    if (c.fill > 0.01) {
      ctx.save(); ctx.beginPath(); ctx.moveTo(x - 21, y - 41); ctx.lineTo(x + 21, y - 41); ctx.bezierCurveTo(x + 19, y - 8, x + 14, y - 3, x, y - 3); ctx.bezierCurveTo(x - 14, y - 3, x - 19, y - 8, x - 21, y - 41); ctx.clip();
      const ly = y - 3 - c.fill * 40; ctx.fillStyle = '#4E2612'; ctx.fillRect(x - 30, ly, 60, 60); ctx.fillStyle = '#C98A4B'; ctx.fillRect(x - 30, ly, 60, 4); ctx.restore();
    }
    ctx.fillStyle = 'rgba(0,0,0,0.10)'; ctx.fillRect(x - 24, y - 44, 48, 3);
  }
  function cafe(ctx, th, t, w, h) {
    const L = 5; t = ((t % L) + L) % L;
    const dark = th === THEME.dark;
    stage(ctx, th, w, h, P(700, 230));
    // back wall: menu board and a shelf of beans
    ctx.fillStyle = th.propA; ctx.beginPath(); ctx.roundRect(70, 60, 260, 140, 10); ctx.fill();
    ctx.fillStyle = th.propB; for (let i = 0; i < 4; i++) { ctx.fillRect(98, 90 + i * 26, 130 - (i % 2) * 34, 6); ctx.fillRect(262, 90 + i * 26, 40, 6); }
    ctx.fillStyle = th.propB; ctx.fillRect(960, 210, 210, 5);
    for (let i = 0; i < 4; i++) { ctx.fillStyle = th.propA; ctx.beginPath(); ctx.roundRect(978 + i * 48, 160, 34, 50, 6); ctx.fill(); }

    const mx = 650, mw = 240, mtop = 170;
    const ghx = mx + 64, ghy = mtop + 100;
    const handle = P(ghx - 104, ghy + 22);
    const cupHome = P(ghx, COUNTER);
    const stackX = 612;
    const pickupX = 1000;
    // ---- choreography (5 s loop) ----
    // 0.00-2.15 shot pulls with the hand on the portafilter
    // 2.15-2.50 hand to the cup; 2.50-2.75 push; the cup slides on to the pickup spot by itself (friction) until 3.35
    // 3.20-4.25 a customer's hand comes in, takes it, leaves
    // 2.80-3.25 hand to the stack, 3.25-3.95 brings a fresh cup under the spouts, 3.95-4.45 back to the handle
    let front = handle, grip = true;
    const fill = 0.84 * eout(seg(t, 0.4, 2.15));
    const cupA = { x: cupHome.x, y: cupHome.y, fill, show: true };
    let cupB = null, cust = null, stackN = 3;
    const behind = P(cupHome.x - 30, COUNTER - 24);
    if (t >= 2.15 && t < 2.5) { front = lp(handle, behind, eio(seg(t, 2.15, 2.5))); grip = false; }
    if (t >= 2.5) {
      const tp = 2.75, T = 0.6, d = pickupX - (cupHome.x + 40);
      if (t < tp) { const s = eio(seg(t, 2.5, tp)); cupA.x = cupHome.x + 40 * s; front = P(cupA.x - 30, behind.y); grip = false; }
      else { const v0 = 2 * d / T, a = v0 / T, dt = Math.min(t - tp, T); cupA.x = cupHome.x + 40 + v0 * dt - 0.5 * a * dt * dt; }
    }
    if (t >= 3.2 && t < 4.25) {
      const inS = eio(seg(t, 3.2, 3.6)), outS = eio(seg(t, 3.7, 4.25));
      const reach = P(pickupX + 26, COUNTER - 30), off = P(1380, COUNTER - 150);
      cust = outS > 0 ? lp(reach, off, outS) : lp(off, reach, inS);
      if (outS > 0) { cupA.x = cust.x - 26; cupA.y = cust.y + 30; }
    }
    if (t >= 4.25) cupA.show = false;
    if (t >= 2.75 && t < 3.25) { front = lp(P(cupHome.x + 10, behind.y), P(stackX, COUNTER - 74), eio(seg(t, 2.75, 3.25))); grip = false; }
    if (t >= 3.25 && t < 3.95) { const s = eio(seg(t, 3.25, 3.95)); const top = P(stackX, COUNTER - 26); const pos = P(lerp(top.x, cupHome.x, s), lerp(top.y, cupHome.y, s) - Math.sin(Math.PI * s) * 34); cupB = { x: pos.x, y: pos.y, fill: 0, show: true }; front = P(pos.x - 30, pos.y - 24); grip = true; stackN = 2; }
    if (t >= 3.95) { cupB = { x: cupHome.x, y: cupHome.y, fill: 0, show: true }; stackN = t > 4.9 ? 3 : 2; front = lp(behind, handle, eio(seg(t, 3.95, 4.45))); grip = t >= 4.45; if (t < 3.95 + 0.001) front = behind; }
    // At the loop point the fresh cup becomes cup A again (empty, under the spouts).
    if (t >= 4.45) { cupA.show = false; }

    const blink = (t % 3.1) > 3.0;
    const lean = 0.05 + 0.025 * Math.sin(t * 1.25 * TAU / 5 * 2) + (t > 2.5 && t < 2.8 ? 0.04 * Math.sin(Math.PI * seg(t, 2.5, 2.8)) : 0);
    const who = person(ctx, { ...BAR, outline: th.outline, lean, headTilt: 0.1 + (t < 2.15 ? 0.05 : 0), front, frontGrip: grip, back: P(BAR.x + 66, COUNTER - 12), backGrip: false, blink }, null);
    counter(ctx, th, w, h);
    // the machine
    const body = ctx.createLinearGradient(mx, 0, mx + mw, 0);
    body.addColorStop(0, dark ? '#6B5B52' : '#B9A796'); body.addColorStop(0.45, dark ? '#A89689' : '#EDE3D9'); body.addColorStop(1, dark ? '#5A4B43' : '#A99583');
    ctx.fillStyle = body; ctx.beginPath(); ctx.roundRect(mx, mtop, mw, COUNTER - mtop - 26, 14); ctx.fill();
    ctx.fillStyle = 'rgba(255,255,255,0.25)'; ctx.fillRect(mx + 10, mtop + 4, mw - 20, 2);
    ctx.fillStyle = '#B8741F'; ctx.beginPath(); ctx.roundRect(mx + 14, mtop + 16, mw - 28, 52, 8); ctx.fill();
    ctx.fillStyle = 'rgba(255,255,255,0.18)'; ctx.fillRect(mx + 24, mtop + 22, mw - 110, 3);
    const gx = mx + mw - 48, gy = mtop + 42;
    ctx.fillStyle = '#F6EEE4'; ctx.beginPath(); ctx.arc(gx, gy, 18, 0, TAU); ctx.fill(); ctx.strokeStyle = '#3A2A24'; ctx.lineWidth = 2.5; ctx.stroke();
    for (let i = 0; i < 7; i++) { const a = -2.4 + i * 0.45; ctx.strokeStyle = '#3A2A24'; ctx.lineWidth = 1.2; ctx.beginPath(); ctx.moveTo(gx + Math.cos(a) * 13, gy + Math.sin(a) * 13); ctx.lineTo(gx + Math.cos(a) * 16, gy + Math.sin(a) * 16); ctx.stroke(); }
    const pull = seg(t, 0.25, 0.7) * (1 - seg(t, 2.1, 2.5));
    const na = -2.4 + pull * 2.5 + Math.sin(t * 23) * 0.05 * pull;
    ctx.strokeStyle = '#C21E2B'; ctx.lineWidth = 2.4; ctx.beginPath(); ctx.moveTo(gx, gy); ctx.lineTo(gx + Math.cos(na) * 13, gy + Math.sin(na) * 13); ctx.stroke();
    for (let i = 0; i < 3; i++) { ctx.fillStyle = '#F4EEE6'; ctx.beginPath(); ctx.roundRect(mx + 40 + i * 44, mtop - 28, 32, 28, 5); ctx.fill(); ctx.fillStyle = 'rgba(0,0,0,0.12)'; ctx.fillRect(mx + 40 + i * 44, mtop - 28, 32, 4); }
    ctx.fillStyle = dark ? '#3A2E29' : '#6E5D52'; ctx.beginPath(); ctx.roundRect(ghx - 30, ghy - 16, 60, 24, 6); ctx.fill();
    ctx.fillStyle = dark ? '#CFC2B8' : '#8E7D72'; ctx.beginPath(); ctx.roundRect(ghx - 36, ghy + 6, 72, 16, 6); ctx.fill();
    ctx.strokeStyle = '#2A1C17'; ctx.lineWidth = 13; ctx.lineCap = 'round'; ctx.beginPath(); ctx.moveTo(ghx - 32, ghy + 14); ctx.lineTo(handle.x, handle.y); ctx.stroke();
    ctx.fillStyle = dark ? '#CFC2B8' : '#8E7D72'; ctx.fillRect(ghx - 13, ghy + 22, 6, 10); ctx.fillRect(ghx + 7, ghy + 22, 6, 10);
    ctx.strokeStyle = dark ? '#C3B4AA' : '#7E6E64'; ctx.lineWidth = 6; ctx.beginPath(); ctx.moveTo(mx + mw - 40, mtop + 100); ctx.quadraticCurveTo(mx + mw - 8, mtop + 130, mx + mw - 26, mtop + 168); ctx.stroke();
    ctx.fillStyle = dark ? '#3A2E29' : '#7E6C60'; ctx.fillRect(mx + 6, COUNTER - 26, mw - 12, 26);
    ctx.fillStyle = dark ? '#2A201C' : '#5E4E44'; for (let i = 0; i < 10; i++) ctx.fillRect(mx + 18 + i * 21, COUNTER - 22, 12, 3);
    // a stack of clean cups on the counter
    for (let i = 0; i < stackN; i++) drawCup(ctx, { x: stackX, y: COUNTER - i * 13, fill: 0, show: true });
    // espresso streams
    if (t > 0.4 && t < 2.45) {
      const tail = seg(t, 2.15, 2.45);
      const topY = ghy + 32 + tail * 60, botY = cupHome.y - 4 - fill * 40;
      for (const so of [-10, 10]) {
        const wob = Math.sin(t * 31 + so) * 1.1;
        ctx.strokeStyle = 'rgba(96,46,18,0.96)'; ctx.lineWidth = 3.4 * (1 - tail * 0.7); ctx.lineCap = 'round';
        ctx.beginPath(); ctx.moveTo(ghx + so, topY); ctx.quadraticCurveTo(ghx + so + wob, (topY + botY) / 2, ghx + so * 0.55, botY); ctx.stroke();
      }
      if (tail > 0) { ctx.fillStyle = 'rgba(96,46,18,0.9)'; for (const so of [-10, 10]) { ctx.beginPath(); ctx.ellipse(ghx + so * 0.8, topY + 14 * tail, 2.2, 3.2, 0, 0, TAU); ctx.fill(); } }
    }
    drawCup(ctx, cupA); drawCup(ctx, cupB);
    // hands go over what they hold
    hand(ctx, who.F.T, Math.atan2(who.F.T.y - who.F.E.y, who.F.T.x - who.F.E.x), BAR.skin, BAR.skinShade, grip);
    hand(ctx, who.B.T, Math.atan2(who.B.T.y - who.B.E.y, who.B.T.x - who.B.E.x), BAR.skinShade, 'rgba(0,0,0,0.25)', false);
    if (cust) customerArm(ctx, cust, '#5E2A1E', '#E0B08E', '#C08C6C', true);
    if (cupA.show) steam(ctx, cupA.x, cupA.y - 46, t, 6, Math.min(1, cupA.fill * 1.2), !dark);
  }

  // ---------- BAR: the bartender, a shaker and a coupe ----------
  const BTD = { x: 410, skin: '#D9A47F', skinShade: '#B9805C', top: '#F2EEE8', topShade: '#CFC7BC', topLit: '#FFFFFF', lower: null, accent: '#1D1412', hair: '#1E1511', style: 'bartender' };
  function drawCoupe(ctx, c, f, th) {
    if (!c || !c.show) return;
    const x = c.x, y = c.y;
    ctx.fillStyle = 'rgba(0,0,0,0.16)'; ctx.beginPath(); ctx.ellipse(x, y + 1, 26, 3.5, 0, 0, TAU); ctx.fill();
    if (f > 0.01) {
      ctx.save(); ctx.beginPath(); ctx.moveTo(x - 46, y - 104); ctx.bezierCurveTo(x - 40, y - 72, x + 40, y - 72, x + 46, y - 104); ctx.closePath(); ctx.clip();
      const ly = y - 79 - f * 24; const g = ctx.createLinearGradient(0, ly, 0, y - 79); g.addColorStop(0, '#E4F08A'); g.addColorStop(1, '#93B934'); ctx.fillStyle = g; ctx.fillRect(x - 50, ly, 100, 40);
      ctx.fillStyle = 'rgba(255,255,255,0.45)'; ctx.fillRect(x - 50, ly, 100, 2); ctx.restore();
    }
    ctx.strokeStyle = th.glass; ctx.lineWidth = 2.6; ctx.fillStyle = th.glassFill;
    ctx.beginPath(); ctx.moveTo(x - 48, y - 106); ctx.bezierCurveTo(x - 42, y - 70, x + 42, y - 70, x + 48, y - 106); ctx.fill(); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(x, y - 79); ctx.lineTo(x, y - 6); ctx.stroke();
    ctx.beginPath(); ctx.ellipse(x, y - 3, 24, 4, 0, 0, TAU); ctx.stroke();
    ctx.fillStyle = 'rgba(255,255,255,0.4)'; ctx.fillRect(x + 32, y - 100, 3, 12);
  }
  function bar(ctx, th, t, w, h) {
    const L = 5; t = ((t % L) + L) % L;
    const dark = th === THEME.dark;
    stage(ctx, th, w, h, P(640, 220));
    for (let r = 0; r < 2; r++) {
      const y = 150 + r * 110; ctx.fillStyle = th.propB; ctx.fillRect(600, y, 600, 5);
      for (let i = 0; i < 9; i++) {
        const bx = 625 + i * 64 + r * 22, hgt = 58 + ((i * 7 + r * 3) % 5) * 9;
        ctx.fillStyle = th.propA; ctx.beginPath(); ctx.roundRect(bx - 12, y - hgt, 24, hgt, 5); ctx.fill(); ctx.fillRect(bx - 4, y - hgt - 16, 8, 18);
        const gl = 0.5 + 0.5 * Math.sin(t * 1.25 * TAU / 5 * 2 + i * 1.7 + r);
        ctx.fillStyle = dark ? `rgba(255,220,170,${0.05 + 0.08 * gl})` : `rgba(255,255,255,${0.25 + 0.3 * gl})`; ctx.fillRect(bx - 8, y - hgt + 6, 3, hgt - 14);
      }
    }
    const coupeX = 640;
    const chest = P(BTD.x + 86, 262), shake = P(BTD.x + 122, 214), pourAt = P(coupeX - 78, COUNTER - 156);
    const tin = { x: chest.x, y: chest.y, ang: 0 };
    let fill = 0, garnish = null, splash = 0, cust = null;
    const coupe = { x: coupeX, y: COUNTER, show: true };
    let coupe2 = null;
    let back;
    // 0-0.35 raise | 0.35-1.95 shake (7 beats) | 1.95-2.35 to the glass, cap off | 2.35-3.35 pour | 3.35-3.7 upright
    // 3.35-3.95 garnish tossed in by the back hand | 3.95-4.75 a customer takes it | 4.45-4.95 new coupe | 4.45-5 tin back to chest
    if (t < 0.35) { const s = eio(seg(t, 0, 0.35)); tin.x = lerp(chest.x, shake.x, s); tin.y = lerp(chest.y, shake.y, s); tin.ang = lerp(0, -0.45, s); }
    else if (t < 1.95) { const s = seg(t, 0.35, 1.95); const ph = s * 7 * TAU; const env = Math.sin(Math.PI * s) * 0.35 + 0.65; tin.x = shake.x + Math.sin(ph) * 20 * env; tin.y = shake.y - Math.sin(ph) * 24 * env; tin.ang = -0.45 + Math.sin(ph + 0.6) * 0.1; }
    else if (t < 2.35) { const s = eio(seg(t, 1.95, 2.35)); tin.x = lerp(shake.x, pourAt.x, s); tin.y = lerp(shake.y, pourAt.y, s) - Math.sin(Math.PI * s) * 16; tin.ang = lerp(-0.45, 0.25, s); }
    else if (t < 3.35) { const s = seg(t, 2.35, 3.35); tin.x = pourAt.x; tin.y = pourAt.y; tin.ang = lerp(0.25, 1.95, eout(clamp(s * 2.0, 0, 1))); fill = eio(seg(t, 2.6, 3.3)); }
    else if (t < 4.45) { const s = eio(seg(t, 3.35, 3.75)); tin.x = pourAt.x; tin.y = pourAt.y; tin.ang = lerp(1.95, 0, s); fill = 1; }
    else { const s = eio(seg(t, 4.45, 5)); tin.x = lerp(pourAt.x, chest.x, s); tin.y = lerp(pourAt.y, chest.y, s); tin.ang = 0; }
    const tinTop = rot(P(tin.x, tin.y - 60), P(tin.x, tin.y), tin.ang);
    const tinMid = rot(P(tin.x - 4, tin.y + 10), P(tin.x, tin.y), tin.ang);
    const rest = P(BTD.x + 104, COUNTER - 12);
    back = t < 1.95 ? tinTop : (t < 2.35 ? lp(tinTop, rest, eio(seg(t, 1.95, 2.35))) : rest);
    // garnish: picked from the rail, tossed on a short arc into the glass (gravity)
    const rel = P(coupeX - 70, COUNTER - 120);
    if (t >= 3.3 && t < 3.6) { back = lp(rest, rel, eio(seg(t, 3.3, 3.6))); garnish = P(back.x + 12, back.y + 4); }
    if (t >= 3.6 && t < 4.45) {
      back = lp(rel, rest, eio(seg(t, 3.75, 4.2)));
      const ft = Math.min(t - 3.6, 0.32), T = 0.32, x0 = rel.x + 12, y0 = rel.y + 4, x1 = coupeX - 4, y1 = COUNTER - 100;
      const g = 1800, vy = (y1 - y0 - 0.5 * g * T * T) / T, vx = (x1 - x0) / T;
      garnish = P(x0 + vx * ft, y0 + vy * ft + 0.5 * g * ft * ft);
      if (t >= 3.92) garnish = P(x1, y1 + Math.sin(Math.min(1, (t - 3.92) / 0.25) * Math.PI) * 2);
    }
    if (t >= 3.92 && t < 4.12) splash = 1 - seg(t, 3.92, 4.12);
    if (t >= 4.1 && t < 4.8) {
      const inS = eio(seg(t, 4.1, 4.4)), outS = eio(seg(t, 4.45, 4.8));
      const reach = P(coupeX + 24, COUNTER - 44), off = P(1380, COUNTER - 170);
      cust = outS > 0 ? lp(reach, off, outS) : lp(off, reach, inS);
      if (outS > 0) { coupe.x = cust.x - 24; coupe.y = cust.y + 44; garnish = P(coupe.x - 4, coupe.y - 100); fill = 1; }
    }
    if (t >= 4.8) { coupe.show = false; garnish = null; }
    if (t >= 4.45) { const s = eout(seg(t, 4.45, 4.95)); coupe2 = { x: coupeX, y: lerp(COUNTER + 110, COUNTER, s), show: true }; back = P(coupeX - 40, coupe2.y - 46); }
    if (t < 4.45 && !(t >= 4.1)) fill = t < 2.35 ? 0 : fill;

    const shakeBob = t > 0.35 && t < 1.95 ? Math.sin(seg(t, 0.35, 1.95) * 7 * TAU) * 0.012 : 0;
    const lean = 0.035 + shakeBob + (t > 1.95 && t < 3.8 ? 0.05 * Math.sin(Math.PI * seg(t, 1.95, 3.8)) : 0);
    const blink = (t % 2.8) > 2.7;
    const drawTin = () => {
      ctx.save(); ctx.translate(tin.x, tin.y); ctx.rotate(tin.ang);
      const g = ctx.createLinearGradient(-26, 0, 26, 0); g.addColorStop(0, '#8E8580'); g.addColorStop(0.4, '#EEE8E3'); g.addColorStop(0.7, '#B9B0AA'); g.addColorStop(1, '#7E7570');
      ctx.fillStyle = g; ctx.beginPath(); ctx.moveTo(-19, 48); ctx.lineTo(19, 48); ctx.lineTo(26, -42); ctx.lineTo(-26, -42); ctx.closePath(); ctx.fill();
      if (t < 1.95) { ctx.beginPath(); ctx.moveTo(-24, -42); ctx.lineTo(24, -42); ctx.lineTo(19, -74); ctx.lineTo(-19, -74); ctx.closePath(); ctx.fillStyle = g; ctx.fill(); ctx.fillStyle = 'rgba(0,0,0,0.2)'; ctx.fillRect(-25, -44, 50, 3); }
      ctx.fillStyle = 'rgba(255,255,255,0.55)'; ctx.fillRect(-9, -36, 3, 78);
      ctx.restore();
    };
    const who = person(ctx, { ...BTD, outline: th.outline, lean, headTilt: 0.05 + (t > 2.1 && t < 3.6 ? 0.14 : 0), front: tinMid, frontGrip: true, back, backGrip: t < 1.95, blink }, () => drawTin());
    if (t < 1.95) hand(ctx, who.B.T, -1.3, BTD.skinShade, 'rgba(0,0,0,0.2)', true);
    counter(ctx, th, w, h);
    // the pour: a stream from the tin's lip falling into the glass
    if (t > 2.5 && t < 3.4) {
      const lip = rot(P(tin.x + 26, tin.y - 42), P(tin.x, tin.y), tin.ang);
      const flowS = seg(t, 2.5, 2.62) * (1 - seg(t, 3.18, 3.4));
      ctx.strokeStyle = 'rgba(214,232,120,0.92)'; ctx.lineWidth = 5.5 * flowS + 0.4; ctx.lineCap = 'round';
      ctx.beginPath(); ctx.moveTo(lip.x, lip.y); ctx.quadraticCurveTo(lip.x + 22, lip.y + 6, coupeX - 6, COUNTER - 84 - fill * 20); ctx.stroke();
    }
    drawCoupe(ctx, coupe, fill, th); drawCoupe(ctx, coupe2, 0, th);
    if (garnish) { ctx.save(); ctx.translate(garnish.x, garnish.y); ctx.rotate(0.35); ctx.fillStyle = '#9BD12F'; ctx.beginPath(); ctx.arc(0, 0, 12, Math.PI, TAU); ctx.fill(); ctx.fillStyle = '#F1FBD2'; ctx.beginPath(); ctx.arc(0, 0, 8, Math.PI, TAU); ctx.fill(); ctx.strokeStyle = '#B6E05A'; ctx.lineWidth = 1.2; for (let k = 1; k < 4; k++) { const a = Math.PI + k * Math.PI / 4; ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(Math.cos(a) * 7.5, Math.sin(a) * 7.5); ctx.stroke(); } ctx.restore(); }
    if (splash > 0) { ctx.fillStyle = `rgba(220,240,140,${splash})`; for (let i = 0; i < 6; i++) { const a = -Math.PI / 2 + (i - 2.5) * 0.42; const r = 10 + 24 * (1 - splash); ctx.beginPath(); ctx.arc(coupeX - 4 + Math.cos(a) * r, COUNTER - 100 + Math.sin(a) * r, 2.4, 0, TAU); ctx.fill(); } }
    hand(ctx, who.F.T, Math.atan2(who.F.T.y - who.F.E.y, who.F.T.x - who.F.E.x), BTD.skin, BTD.skinShade, true);
    if (t >= 1.95) hand(ctx, who.B.T, Math.atan2(who.B.T.y - who.B.E.y, who.B.T.x - who.B.E.x), BTD.skinShade, 'rgba(0,0,0,0.2)', t >= 3.3 && t < 3.6);
    if (cust) customerArm(ctx, cust, '#3B2A20', '#B97F5A', '#9A6444', true);
  }

  window.SCENES = { restaurant, cafe, bar, THEME };
})();
