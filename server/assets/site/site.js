/* The merch page: write on the bars printed on the pictures. Ink stays on this device; nothing is sent. */
// Where each bar is on its 1600 x 1800 picture (merch-pictures/bars.json).
const BARS = {
  sweatshirt: [663, 775, 887, 1000, 1112].map((y) => [532, y, 541, 95]),
  hoodie: [[735, 486, 339, 69], [905, 587, 168, 69], [805, 687, 269, 69]],
};
const store = { get(k) { try { return JSON.parse(localStorage.getItem(k)) || {}; } catch { return {}; } }, set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* private window */ } } };

class Bar {
  constructor(el, key, piece) {
    this.el = el; this.key = key; this.piece = piece;
    this.c = document.createElement("canvas"); this.c.setAttribute("aria-hidden", "true"); this.g = this.c.getContext("2d");
    this.s = document.createElement("span"); this.s.className = "said"; el.append(this.s, this.c);
    const was = store.get(key); this.ink = was.ink || []; this.text = was.text || "";
    new ResizeObserver(() => this.size()).observe(el);
    el.addEventListener("pointerdown", (e) => this.down(e)); el.addEventListener("pointermove", (e) => this.move(e));
    for (const t of ["pointerup", "pointercancel"]) el.addEventListener(t, () => this.up());
    // A finger is too wide for these bars on a phone, so a tap there types instead.
    el.addEventListener("click", () => { if (this.tap) this.type(); });
  }
  size() {
    const d = Math.min((devicePixelRatio || 1) * 1.5, 3); this.w = this.el.clientWidth; this.h = this.el.clientHeight;
    this.c.width = this.w * d; this.c.height = this.h * d; this.g.setTransform(d, 0, 0, d, 0, 0); this.show();
  }
  /** Strokes are kept in bar heights, so they fit at every screen size. */
  show() {
    const g = this.g, k = this.h; if (!k) return; g.clearRect(0, 0, this.w, k); g.strokeStyle = g.fillStyle = "#1E1A16"; g.lineCap = g.lineJoin = "round"; g.lineWidth = .085 * k;
    for (const s of this.ink) {
      g.beginPath(); if (s.length === 1) { g.arc(s[0][0] * k, s[0][1] * k, .05 * k, 0, 7); g.fill(); continue; }
      g.moveTo(s[0][0] * k, s[0][1] * k); for (let i = 1; i < s.length - 1; i++) g.quadraticCurveTo(s[i][0] * k, s[i][1] * k, (s[i][0] + s[i + 1][0]) / 2 * k, (s[i][1] + s[i + 1][1]) / 2 * k);
      g.lineTo(s.at(-1)[0] * k, s.at(-1)[1] * k); g.stroke();
    }
    this.s.textContent = this.text; let f = k * .74; this.s.style.fontSize = f + "px"; if (this.s.scrollWidth > this.w) this.s.style.fontSize = f * this.w / this.s.scrollWidth * .97 + "px";
  }
  at(e) { const r = this.el.getBoundingClientRect(); return [+((e.clientX - r.left) / r.height).toFixed(3), +((e.clientY - r.top) / r.height).toFixed(3)]; }
  down(e) {
    this.tap = false; if (this.field || e.button) return;
    if (e.pointerType === "touch" && this.h < 44) { this.tap = true; return; }
    if (this.text) return; e.preventDefault(); this.el.setPointerCapture(e.pointerId); this.cur = [this.at(e)]; this.ink.push(this.cur); this.show();
  }
  move(e) { if (!this.cur) return; for (const v of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) { const p = this.at(v), l = this.cur.at(-1); if (Math.hypot(p[0] - l[0], p[1] - l[1]) > .02) this.cur.push(p); } this.show(); }
  up() { if (this.cur) { this.cur = null; this.save(); } }
  save() { store.set(this.key, { ink: this.ink.slice(-120), text: this.text }); this.piece.buttons(); }
  type() {
    if (this.field) return; const i = document.createElement("input"); i.maxLength = 24; i.value = this.text; i.autocomplete = "off"; i.setAttribute("aria-label", "Your favourite spot");
    i.style.fontSize = Math.max(16, this.h * .74) + "px"; this.field = i; this.ink = []; this.text = ""; this.show(); this.el.append(i); i.focus();
    i.onblur = () => { this.field = null; this.text = i.value.trim(); i.remove(); this.show(); this.save(); }; i.onkeydown = (e) => { if (e.key === "Enter") i.blur(); };
  }
}

for (const box of document.querySelectorAll("[data-piece]")) {
  const name = box.dataset.piece, tools = document.querySelector(`[data-for="${name}"]`), piece = { buttons() { const any = bars.some((b) => b.ink.length || b.text); clear.hidden = !any; } };
  const bars = BARS[name].map(([x, y, w, h], i) => {
    const el = document.createElement("div"); el.className = "write"; Object.assign(el.style, { left: x / 16 + "%", top: y / 18 + "%", width: w / 16 + "%", height: h / 18 + "%" }); box.append(el); return new Bar(el, `ink:${name}:${i}`, piece);
  });
  const button = (label, fn) => { const b = document.createElement("button"); b.type = "button"; b.textContent = label; b.onclick = fn; tools.append(b); return b; };
  button("Write on it", () => { const r = box.getBoundingClientRect(); if (r.top < 0 || r.bottom > innerHeight + r.height / 2) box.scrollIntoView({ block: "center" }); (bars.find((b) => !b.ink.length && !b.text) || bars[0]).type(); });
  const clear = button("Clear", () => { for (const b of bars) { b.ink = []; b.text = ""; b.show(); b.save(); } });
  piece.buttons(); document.fonts.load("40px Marker").then(() => bars.forEach((b) => b.show()));
}
