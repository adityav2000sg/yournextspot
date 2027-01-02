/* The handwriting on the first screen, the demos inside the phones, Ask Chili, and the price switch. Nothing is tracked. */
const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
const seen = (el, fn, o) => new IntersectionObserver((es) => es.forEach((e) => fn(e.isIntersecting, e)), o).observe(el);

// A place is written on the bar, stays long enough to read, and the next one follows.
(() => {
  const bar = document.querySelector(".bar"); if (!bar || still) return;
  const s = bar.firstElementChild, words = bar.dataset.words.split("|"); let i = 0, on = true;
  seen(bar, (v) => { on = v; });
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const write = async () => {
    for (;;) {
      s.textContent = words[i]; const t = 50 * words[i].length;
      await s.animate([{ clipPath: "inset(0 100% 0 0)" }, { clipPath: "inset(0 0 0 0)" }], { duration: t, fill: "forwards" }).finished;
      await wait(2000); while (!on || document.hidden) await wait(600);
      await s.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 220, fill: "forwards" }).finished;
      i = (i + 1) % words.length; s.getAnimations().forEach((a) => a.cancel());
    }
  };
  document.fonts.load("20px Marker").then(write, write);
})();

/* ---------- The demos ----------
   A demo is a screen whose parts carry data-in / data-out: the step they arrive and leave on. SCENES says when each step
   happens (milliseconds) and which button goes down for it. They run at the speed of someone who knows the app. Only the
   phone nearest the middle of the window plays. */
const SCENES = {
  log: { slide: [450, 1250], at: [0, 0, 0, 0, 0, 1980, 2220, 0, 2750, 3150], press: { 5: ".f1", 6: ".f2", 8: ".done" }, end: 5400 },
  map: { at: [0, 120, 175, 230, 285, 340, 395, 450, 850, 0, 1900], press: { 10: ".mk1" }, end: 4300 },
  friends: { at: [0, 0, 800, 980, 1050, 1120, 0, 2100], press: { 2: ".first", 7: ".save" }, end: 4200 },
  together: { at: [0, 500, 850, 0, 0, 1700, 2200], press: { 5: ".send" }, end: 4700 },
  bill: { at: [0, 0, 700, 0, 1500, 0, 2100], press: { 2: ".split", 4: ".t1", 6: ".t2" }, end: 4200 },
  plan: { at: [150, 500, 900, 0, 1600, 2000, 2700], press: { 4: ".d2", 6: ".book" }, end: 4800 },
  showdown: { at: [0, 0, 750, 0, 1500, 0, 1850, 2050], press: { 2: ".no", 4: ".yes" }, end: 4500 },
  trip: { at: [0, 250, 550, 800, 0, 1250, 1400, 1480, 1560, 1640], press: { 5: ".mk" }, end: 4700 },
  type: { at: [0, 100, 160, 220, 0, 800, 950], count: true, end: 4200 },
};
// Until ticking people off is in the app, the bill stops at who owes what.
if (!document.getElementById("s-bill").content.querySelector(".t1")) SCENES.bill = { at: [0, 0, 700, 1300], press: { 2: ".split" }, end: 3900 };

/** The rating card, moved the way the app moves it. 0 is Never again, 4 is Obsessed; it snaps when let go. */
class Rate {
  constructor(el, held, left) {
    this.el = el; this.words = [...el.querySelectorAll(".verdict b")]; this.lines = [...el.querySelectorAll(".vline p")]; this.x = 0;
    const at = (e) => { const r = el.querySelector(".line").getBoundingClientRect(), t = r.height; return Math.min(4, Math.max(0, (e.clientX - r.left - t / 2) / (r.width - t) * 4)); };
    let from = null;
    el.addEventListener("click", (e) => e.stopPropagation());
    el.addEventListener("pointerdown", (e) => { from = e.clientX; });
    el.addEventListener("pointermove", (e) => { if (from === null) return; if (!this.mine && Math.abs(e.clientX - from) > 5) { this.mine = true; held(); el.setPointerCapture(e.pointerId); el.classList.add("held"); } if (this.mine) { cancelAnimationFrame(this.af); this.to(at(e)); } });
    const up = (e) => { if (from === null) return; if (!this.mine) { if (e.type === "pointercancel") { from = null; return; } held(); this.to(at(e)); } from = null; this.mine = false; el.classList.remove("held"); this.glide(Math.round(this.x), 160); left(); };
    el.addEventListener("pointerup", up); el.addEventListener("pointercancel", up);
  }
  to(x) {
    this.x = x; const n = Math.round(x); this.say?.(n); this.el.style.setProperty("--x", x); this.el.classList.add("rated");
    for (let i = 0; i < 5; i++) { this.el.classList.toggle("v" + (i + 1), i === n); this.words[i].classList.toggle("on", i === n); this.words[i].classList.toggle("past", i < n); this.lines[i].classList.toggle("on", i === n); }
  }
  glide(x, ms, then) {
    cancelAnimationFrame(this.af); const a = this.x, t0 = performance.now();
    const go = (t) => { const p = Math.min(1, Math.max(0, t - t0) / ms); this.to(a + (x - a) * (p < .5 ? 2 * p * p : 1 - (2 - 2 * p) ** 2 / 2)); if (p < 1) this.af = requestAnimationFrame(go); else then?.(); };
    this.af = requestAnimationFrame(go);
  }
  reset() { cancelAnimationFrame(this.af); this.to(0); this.el.classList.remove("rated", "held"); }
  stop() { cancelAnimationFrame(this.af); this.el.classList.remove("held"); }
}
class Demo {
  constructor(scr) {
    this.el = scr; this.k = SCENES[scr.dataset.scene]; scr.append(document.getElementById("s-" + scr.dataset.scene).content.cloneNode(true));
    this.press = {}; for (const [n, q] of Object.entries(this.k.press ?? {})) { const b = scr.querySelector(q); b.classList.add("press"); this.press[n] = b; }
    this.parts = [...scr.querySelectorAll("[data-in],[data-out]")].map((e) => [e, +(e.dataset.in ?? 0), +(e.dataset.out ?? 99)]); this.t = [];
    const card = scr.querySelector(".rate");
    // Anyone can take the slider themselves; once they let go, the rest of the visit follows from there.
    if (card) this.rate = new Rate(card, () => { this.stop(); this.step(0); }, () => { if (!still) this.run(this.done, 5); });
    // The logged card says whatever was picked.
    if (card) this.rate.say = (n) => { scr.querySelector(".up .r use").setAttribute("href", ["#x", "#minus", "#thumb", "#back", "#heart"][n]); scr.querySelector(".up .r b").textContent = this.rate.words[n].textContent; };
    this.step(still ? 98 : 0); if (still) this.rate?.to(4);
  }
  step(n) { for (const [e, a, b] of this.parts) e.classList.toggle("on", n >= a && n < b); }
  go(ms, fn) { this.t.push(setTimeout(fn, ms)); }
  play(done) {
    if (this.rate?.mine) { this.done = done; return; }
    this.stop(); if (still) return;
    this.el.classList.add("cut"); this.rate?.reset(); this.step(-1); if (!this.k.at[0]) this.step(0); void this.el.offsetWidth; this.el.classList.remove("cut");
    this.run(done, 0);
  }
  /** Everything from step `first` on. */
  run(done, first) {
    this.done = done; const { at, slide, end, count } = this.k, early = first ? at[first] - 500 : 0;
    if (slide && !first) this.go(slide[0], () => { this.rate.el.classList.add("held"); this.rate.to(0); this.rate.glide(4, slide[1], () => this.rate.el.classList.remove("held")); });
    at.forEach((ms, n) => {
      if (!ms || n < first) return; const b = this.press[n];
      if (b) { this.go(ms - early - 110, () => b.classList.add("down")); this.go(ms - early + 40, () => b.classList.remove("down")); }
      this.go(ms - early, () => this.step(n));
    });
    if (count) this.el.querySelectorAll("[data-n]").forEach((b, i) => { const to = +b.dataset.n; for (let j = 0; j <= 10; j++) this.go(at[i + 1] + j * 40, () => { b.textContent = Math.round(to * j / 10); }); });
    this.go(end - early, () => (this.done ? this.done() : this.play()));
  }
  stop() { this.t.forEach(clearTimeout); this.t = []; this.rate?.stop(); Object.values(this.press).forEach((b) => b.classList.remove("down")); }
  rest() { if (!this.t.length) return; this.stop(); this.step(98); this.rate?.to(4); this.el.querySelectorAll("[data-n]").forEach((b) => { b.textContent = b.dataset.n; }); }
}

const phones = [];
document.querySelectorAll(".phone").forEach((p) => {
  const demos = [...p.querySelectorAll("[data-scene]")].map((s) => new Demo(s)); if (!demos.length) return;
  const o = { p, demos, now: 0, show(n) { if (n !== this.now) demos[this.now].rest(); this.now = n; demos.forEach((d, i) => d.el.classList.toggle("on", i === n)); p.setAttribute("data-now", n); }, play() { demos[this.now].play(this.next); }, rest() { demos[this.now].rest(); } };
  demos[0].el.classList.add("on"); phones.push(o); p.addEventListener("click", () => { if (live === o) o.play(); });
});

// The friends section: four buttons, one phone. It moves on by itself until someone chooses.
document.querySelectorAll(".show").forEach((sec) => {
  const o = phones.find((x) => sec.contains(x.p)), tabs = [...sec.querySelectorAll("[data-go]")]; if (!o || !tabs.length) return;
  const words = [...sec.querySelectorAll("[data-for]")];
  const pick = (n) => { o.show(n); tabs.forEach((b, i) => b.setAttribute("aria-pressed", i === n)); words.forEach((w, i) => w.classList.toggle("on", i === n)); };
  o.next = () => { pick((o.now + 1) % tabs.length); o.play(); };
  tabs.forEach((b, n) => { b.onclick = () => { o.next = null; pick(n); near(o.p); live = o; o.play(); }; }); pick(0);
});
const near = (p) => p.scrollIntoView({ block: "nearest", behavior: still ? "auto" : "smooth" });

// How it works: the step in the middle of a laptop's window decides what the phone beside it plays.
const stay = phones.find((x) => x.p.matches(".stay")), steps = [...document.querySelectorAll(".how li")];
let live = null, due = 0;
const look = () => {
  due = 0; const mid = innerHeight / 2;
  if (stay?.p.offsetParent) { const n = Math.max(0, steps.findLastIndex((li) => li.getBoundingClientRect().top < mid)); if (n !== stay.now) { stay.show(n); if (live === stay) stay.play(); } }
  let best = null, far = Infinity;
  for (const o of phones) { const r = o.p.getBoundingClientRect(); if (!r.height) continue; const d = Math.abs((r.top + r.bottom) / 2 - mid); if (d < far && Math.min(r.bottom, innerHeight) - Math.max(r.top, 0) > r.height * .55) { far = d; best = o; } }
  if (document.hidden) best = null;
  if (best !== live) { live?.rest(); live = best; live?.play(); }
};
const soon = () => { due ||= requestAnimationFrame(look); };
addEventListener("scroll", soon, { passive: true }); addEventListener("resize", soon); addEventListener("load", soon); document.addEventListener("visibilitychange", look); look();

// Free and Pro: what it costs by the year or by the month.
document.querySelectorAll(".term button").forEach((b) => { b.onclick = () => {
  b.parentNode.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", x === b));
  const s = document.querySelector(".pro .sum"); s.querySelector("b").textContent = b.dataset.sum; s.querySelector("span").textContent = b.dataset.per;
}; });

// Ask Chili: three questions, with the answers the app gives in its demo.
(() => {
  const sec = document.querySelector(".ask"); if (!sec) return;
  const ASKS = [
    { q: "Where’s good for a negroni?", v: 0, a: ["t|Jigger & Pony", "n|Priya had the negroni and loved it.", "r|Native|Priya had the negroni and loved it"] },
    { q: "Is Den worth it?", v: 1, a: ["t|Yes, I’d go.", "n|Mei: “The fried chicken, in a takeaway box. Go.”"] },
    { q: "How many bars have I been to?", v: 0, a: ["t|3 bars", "r|Bar Benfiddich|Sun, Dec 27", "r|Attaboy|Wed, Dec 23", "r|Bar Termini|Wed, Nov 11"] },
  ];
  const talk = sec.querySelector(".talk"), films = [...sec.querySelectorAll("video")], box = sec.querySelector(".asks"); let timers = [], now = 0, auto = !still;
  const stop = () => { timers.forEach(clearTimeout); timers = []; films.forEach((f) => f.pause()); };
  const play = (i) => {
    stop(); now = i; const k = ASKS[i]; [...box.children].forEach((b, n) => b.setAttribute("aria-pressed", n === i));
    talk.replaceChildren(...[`q|${k.q}`, ...k.a].map((l) => { const [c, a, b] = l.split("|"), d = document.createElement("div"); d.className = c === "r" ? "r0" : c; if (b) { const e = document.createElement("b"), s = document.createElement("span"); e.textContent = a; s.textContent = b; d.append(e, s); } else d.textContent = a; return d; }));
    films.forEach((f, n) => f.classList.toggle("on", n === k.v)); films[k.v].currentTime = 0; films[k.v].playbackRate = 1.6; films[k.v].play()?.catch(() => {});
    [...talk.children].forEach((d, n) => timers.push(setTimeout(() => d.classList.add("in"), n ? 620 + n * 90 : 100)));
    if (auto) timers.push(setTimeout(() => play((i + 1) % ASKS.length), 4800));
  };
  ASKS.forEach((k, i) => { const b = document.createElement("button"); b.type = "button"; b.textContent = k.q; b.onclick = () => { auto = false; talk.setAttribute("aria-live", "polite"); play(i); near(sec.querySelector(".phone")); }; box.append(b); });
  talk.removeAttribute("aria-live"); // only read out once someone asks
  seen(sec.querySelector(".phone"), (v) => v ? play(now) : stop(), { threshold: .3 });
})();
