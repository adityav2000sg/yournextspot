/* The bars you can write on, the camera roll, and nothing else. No tracking, no libraries. */
const ROOT = new URL(".", document.currentScript.src).href;
const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
const store = { get(k) { try { return JSON.parse(localStorage.getItem(k)); } catch { return null; } }, set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* private window */ } } };

/* ---------- Bars ----------
   Ink is kept as strokes measured in bar heights, so what someone writes on the first screen
   reads the same on any other bar on the site. data-ink names what is kept; bars that share it share the ink. */
class Bar {
  constructor(el) {
    this.el = el; this.key = el.dataset.ink; this.samples = (el.dataset.samples || "").split("|").filter(Boolean);
    this.c = document.createElement("canvas"); this.c.setAttribute("aria-hidden", "true"); this.g = this.c.getContext("2d");
    this.s = document.createElement("span"); this.s.className = "sample"; this.s.setAttribute("aria-hidden", "true");
    el.append(this.s, this.c);
    const saved = store.get("ink:" + this.key) || {};
    this.ink = saved.ink || []; this.text = saved.text || "";
    new ResizeObserver(() => this.size()).observe(el);
    const tools = document.querySelector(`[data-for="${el.id}"]`);
    if (tools) {
      const b = (label, fn) => { const x = document.createElement("button"); x.type = "button"; x.textContent = label; x.onclick = fn; tools.append(x); return x; };
      this.bWrite = b("Write yours", () => { this.pen(); });
      this.bType = b("Type it instead", () => this.type());
      this.bClear = b("Clear", () => this.clear());
    }
    el.addEventListener("pointerdown", (e) => this.down(e)); el.addEventListener("pointermove", (e) => this.move(e));
    for (const t of ["pointerup", "pointercancel"]) el.addEventListener(t, () => this.up());
    if (this.ink.length || this.text) this.pen(true); else this.demo();
    this.buttons();
  }
  buttons() {
    if (!this.bWrite) return;
    const has = this.group().some((b) => b.ink.length > 0 || !!b.text || !!b.field);
    this.bWrite.hidden = this.mine; this.bType.hidden = !this.mine || has; this.bClear.hidden = !has;
  }
  /** Bars in one list share one set of buttons. */
  group() { const l = this.el.closest(".list"); return l ? bars.filter((b) => l.contains(b.el)) : [this]; }
  size() {
    const r = this.el.getBoundingClientRect(), d = Math.min(devicePixelRatio || 1, 2);
    this.w = this.el.clientWidth; this.h = this.el.clientHeight; this.scale = this.w / (r.width || this.w);
    this.c.width = this.w * d; this.c.height = this.h * d; this.g.setTransform(d, 0, 0, d, 0, 0); this.draw();
  }
  draw() {
    const g = this.g; if (!this.h) return; g.clearRect(0, 0, this.w, this.h); g.strokeStyle = g.fillStyle = "#1E1A16"; g.lineCap = g.lineJoin = "round";
    // Ink made on a wider bar is shrunk to fit this one.
    let far = 0; for (const s of this.ink) for (const p of s) far = Math.max(far, p[0]);
    const k = Math.min(1, (this.w / this.h - .12) / (far || 1)) * this.h, top = (this.h - k) / 2;
    for (const s of this.ink) {
      if (s.length === 1) { g.beginPath(); g.arc(s[0][0] * k, top + s[0][1] * k, .034 * k, 0, 7); g.fill(); continue; }
      for (let i = 1; i < s.length; i++) {
        const a = s[i - 1], b = s[i], p = s[i - 2] || a;
        g.lineWidth = b[2] * k; g.beginPath(); g.moveTo((p[0] + a[0]) / 2 * k, top + (p[1] + a[1]) / 2 * k);
        g.quadraticCurveTo(a[0] * k, top + a[1] * k, (a[0] + b[0]) / 2 * k, top + (a[1] + b[1]) / 2 * k); g.stroke();
      }
    }
  }
  at(e) { const r = this.el.getBoundingClientRect(); return [+((e.clientX - r.left) / r.height).toFixed(3), +((e.clientY - r.top) / r.height).toFixed(3)]; }
  down(e) {
    if (this.field) return;
    // On a phone the page has to stay scrollable, so the marker comes out after a tap; a mouse just writes.
    if (e.pointerType === "touch" && !this.mine) { this.pen(); return; }
    if (e.button) return;
    if (this.text) return;
    this.pen(); this.el.setPointerCapture(e.pointerId); this.cur = [[...this.at(e), .075]]; this.ink.push(this.cur); this.last = performance.now(); this.draw(); e.preventDefault();
  }
  move(e) {
    if (!this.cur) return;
    for (const v of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) {
      const p = this.at(v), l = this.cur.at(-1), far = Math.hypot(p[0] - l[0], p[1] - l[1]); if (far < .012) continue;
      // A fat marker thins a little when it moves fast.
      this.cur.push([...p, +(l[2] * .8 + Math.max(.05, .085 - far * .25) * .2).toFixed(3)]);
    }
    this.draw();
  }
  up() { if (!this.cur) return; this.cur = null; this.save(); }
  save() { store.set("ink:" + this.key, { ink: this.ink.slice(-120), text: this.text }); for (const b of bars) { if (b !== this && b.key === this.key) b.take(this); b.buttons(); } }
  take(o) { this.ink = o.ink; this.text = o.text; this.pen(true); this.s.textContent = this.text; this.draw(); this.buttons(); }
  pen(quiet) {
    clearTimeout(this.timer);
    if (!this.mine) { this.mine = true; this.s.className = "sample"; this.s.style.transition = "none"; }
    this.s.textContent = this.text; this.s.style.clipPath = this.text ? "none" : ""; if (this.text) this.fit();
    if (!quiet) this.el.classList.add("pen"); this.buttons();
  }
  type() {
    this.pen(); const i = document.createElement("input"); i.maxLength = 22; i.setAttribute("aria-label", "Your favourite spot"); i.autocomplete = "off"; this.field = i; this.el.append(i); i.focus(); this.buttons();
    const done = () => { if (this.field !== i) return; this.field = null; this.text = i.value.trim(); i.remove(); this.pen(); this.save(); };
    i.onblur = done; i.onkeydown = (e) => { if (e.key === "Enter") i.blur(); };
  }
  clear() { for (const b of this.group()) b.wipe(); }
  wipe() { this.ink = []; this.text = ""; this.field?.remove(); this.field = null; this.pen(); this.draw(); this.save(); }
  fit() { this.s.style.fontSize = ""; const w = this.s.scrollWidth, h = this.el.clientWidth; if (w > h) this.s.style.fontSize = h / w * .96 * parseFloat(getComputedStyle(this.s).fontSize) + "px"; }
  demo() {
    if (!this.samples.length) return;
    let i = 0; const next = () => {
      if (this.mine) return; const t = this.samples[i % this.samples.length]; i++;
      this.s.className = "sample"; this.s.textContent = t; this.fit(); this.s.style.setProperty("--t", t.length * 75 + "ms"); void this.s.offsetWidth; this.s.classList.add("go");
      if (!still && this.samples.length > 1) this.timer = setTimeout(next, t.length * 75 + 2300);
    };
    document.fonts.load("60px Marker").then(next, next);
  }
}
let bars = [];
bars = [...document.querySelectorAll(".write")].map((e) => new Bar(e));
for (const b of bars) b.buttons();

/* ---------- Camera roll ---------- */
const roll = document.querySelector(".roll");
if (roll) {
  const FOOD = [["24182335", "Sam’s tacos"], ["40000090", "Ramen"], ["17571861", "Priya’s 30th"], ["38845229", "Hot chicken"], ["14538480", "Seaside pizza"], ["19972381", "Iced latte"], ["27177296", "Istanbul"], ["3417441", "First drink"], ["15818982", "Match night"], ["25390102", "Dumplings"], ["8794810", "Cucumber gin"], ["16446206", "Laksa"], ["17205943", "Coffee, Lisbon"], ["5848710", "Tacos again"], ["36701471", "Dad’s kebabs"], ["24871544", "New Year"], ["39999755", "Spicy ramen"], ["9220881", "Long lunch"], ["12326169", "Lumpia"], ["33097111", "Brunch"], ["3167993", "Late burger"], ["35495061", "Terrace lunch"], ["20488450", "Meze at home"], ["17517943", "Anniversary"], ["11432074", "Movie night"], ["12394056", "Two colas"], ["8448079", "Taco stand"], ["29935507", "Set lunch"]];
  const MORE = ["9543813", "11519277", "540533", "8882936", "20488720", "4958518", "39640990", "7243881", "28445970", "12173356", "8008626", "2067403"];
  const REST = ["236606", "347687", "2056864", "3646733", "14647295", "5942622", "6151202", "6915501", "8970532", "9980775", "10117264", "11364283", "12140712", "12720523", "14599900", "15216662", "18344080", "18512715", "19823543", "20375484", "20708738", "22039004", "35429165", "41444465", "10208794", "11144819", "5071151"];
  const stage = roll.querySelector(".stage"), wall = roll.querySelector(".wall"), mid = roll.querySelector(".mid");
  let far = 0, width = 0;
  const build = () => {
    if (innerWidth === width) return; width = innerWidth; // the address bar hiding on a phone is not a new layout
    const cols = width <= 800 ? 4 : width <= 1200 ? 6 : 10, H = stage.clientHeight, size = (stage.clientWidth - (cols - 1) * 2) / cols + 2, shown = Math.ceil(H / size), before = still ? 0 : Math.ceil(shown * 2.2);
    const mw = cols === 10 ? 6 : 4, mh = cols === 4 ? 3 : 2, mx = (cols - mw) / 2, my = Math.max(1, Math.round((H / size - mh) / 2));
    Object.assign(mid.style, { left: mx * size - (mx ? 2 : 0) + "px", width: mw * size + (mx ? 2 : 0) + "px", top: my * size - 2 + "px", height: mh * size + 2 + "px" });
    wall.style.gridTemplateColumns = `repeat(${cols},minmax(0,1fr))`; wall.textContent = "";
    let f = 0, m = 0, r = 0; const all = [];
    for (let y = 0; y < before + shown; y++) for (let x = 0; x < cols; x++) {
      const t = document.createElement("div"); t.className = "t"; const ly = y - before, last = ly >= 0, under = last && ly >= my && ly < my + mh && x >= mx && x < mx + mw;
      const beside = ly >= my && ly < my + mh, keep = last && !under && (beside || (x + ly) % 2 === 0) && (ly + 1) * size < H + size * .3;
      let id, label; if (keep) [id, label] = FOOD[f++ % FOOD.length]; else id = (x * 5 + y * 3) % 7 < 3 && !last ? MORE[m++ % MORE.length] : REST[r++ % REST.length];
      { const i = new Image(); i.decoding = "async"; i.loading = y < before ? "lazy" : "eager"; i.alt = ""; i.src = `${ROOT}img/roll/${id}.webp`; t.append(i); }
      if (keep) { t.classList.add("keep"); const b = document.createElement("b"); b.textContent = label; t.append(b); }
      t.style.setProperty("--d", ((x * 7 + y * 11) % 10) * .05 + "s"); all.push(t);
    }
    wall.append(...all); far = before * size; go();
  };
  const go = () => {
    const r = roll.getBoundingClientRect(), p = still ? 1 : Math.min(1, Math.max(0, -r.top / (r.height - innerHeight)));
    wall.style.transform = `translateY(${-Math.min(1, p / .5) * far}px)`; roll.classList.toggle("found", p > .58);
  };
  // The pictures wait until the visitor is near them.
  new IntersectionObserver((e, o) => { if (e[0].isIntersecting) { o.disconnect(); build(); addEventListener("resize", build); addEventListener("scroll", go, { passive: true }); } }, { rootMargin: "900px" }).observe(roll);
}
