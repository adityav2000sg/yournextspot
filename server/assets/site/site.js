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
      s.textContent = words[i]; const t = 90 * words[i].length;
      await s.animate([{ clipPath: "inset(0 100% 0 0)" }, { clipPath: "inset(0 0 0 0)" }], { duration: t, fill: "forwards" }).finished;
      await wait(3200); while (!on || document.hidden) await wait(600);
      await s.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 220, fill: "forwards" }).finished;
      i = (i + 1) % words.length; s.getAnimations().forEach((a) => a.cancel());
    }
  };
  document.fonts.load("20px Marker").then(write, write);
})();

/* ---------- The demos ----------
   A demo is a screen whose parts carry data-in / data-out: the step they arrive and leave on. SCENES says when each step happens
   (milliseconds) and what the finger touches. Only the phone nearest the middle of the window plays. */
const SCENES = {
  log: { at: [0, 1300, 1700, 2100, 2550, 3900, 4700, 0, 5900, 6700], tap: { 1: ".line i", 5: ".f1 .av", 6: ".f2 .av", 8: ".done" }, drag: 4, end: 9600 },
  map: { at: [0, 900, 1500, 0, 3600, 5000], tap: { 4: [20, 58] }, end: 8000 },
  friends: { at: [0, 0, 1700, 2150, 2450, 2750, 0, 4700], tap: { 2: ".first .av", 7: ".save" }, end: 7600 },
  together: { at: [0, 1400, 2600, 0, 0, 4200, 5400], tap: { 5: ".send" }, end: 8400 },
  bill: { at: [0, 0, 1700, 0, 3500, 0, 5000], tap: { 2: ".split", 4: ".t1", 6: ".t2" }, end: 7800 },
  plan: { at: [500, 1500, 2700, 0, 4300, 5200, 6700], tap: { 4: ".d2", 6: ".book" }, end: 9200 },
  showdown: { at: [0, 0, 1900, 0, 3800, 0, 4600, 5300], tap: { 2: ".no", 4: ".yes" }, end: 8200 },
  trip: { at: [0, 700, 1700, 2300, 0, 3600, 4200, 4700, 5200, 5700], tap: { 5: ".mk" }, end: 9200 },
  type: { at: [0, 500, 900, 1300, 0, 2300, 2900], count: true, end: 7200 },
};
// Until ticking people off is in the app, the bill stops at who owes what.
if (!document.getElementById("s-bill").content.querySelector(".t1")) SCENES.bill = { at: [0, 0, 1700, 3000], tap: { 2: ".split" }, end: 6400 };
class Demo {
  constructor(scr) {
    this.el = scr; this.k = SCENES[scr.dataset.scene]; scr.append(document.getElementById("s-" + scr.dataset.scene).content.cloneNode(true));
    this.f = document.createElement("i"); this.f.className = "finger"; scr.append(this.f);
    this.parts = [...scr.querySelectorAll("[data-in],[data-out]")].map((e) => [e, +(e.dataset.in ?? 0), +(e.dataset.out ?? 99)]); this.t = []; this.step(still ? 98 : 0);
  }
  step(n) { for (const [e, a, b] of this.parts) e.classList.toggle("on", n >= a && n < b); for (let i = 1; i < 5; i++) this.el.classList.toggle("at" + i, Math.min(n, 4) === i); }
  spot(to) { // where the finger goes, in the phone's own pixels
    const w = this.el.clientWidth; if (Array.isArray(to)) return [to[0] * w / 100, to[1] * w / 100];
    let e = this.el.querySelector(to), x = e.offsetWidth / 2, y = e.offsetHeight / 2; for (; e && e !== this.el; e = e.offsetParent) { x += e.offsetLeft; y += e.offsetTop; } return [x, y];
  }
  move(to) { const [x, y] = this.spot(to); this.f.style.transform = `translate(${x}px,${y}px)`; this.f.classList.add("on"); }
  play(done) {
    this.stop(); if (still) return; const go = (ms, fn) => this.t.push(setTimeout(fn, ms)), { at, tap = {}, drag, end, count } = this.k;
    this.el.classList.add("cut"); this.step(-1); this.step(0); void this.el.offsetWidth; this.el.classList.remove("cut");
    at.forEach((ms, n) => {
      if (n && !ms) return; if (n) go(ms, () => this.step(n)); else if (ms) { this.step(-1); go(ms, () => this.step(0)); }
      if (tap[n]) { go(Math.max(0, ms - 750), () => this.move(tap[n])); go(ms - 130, () => this.f.classList.add("hit")); if (!(drag && n === 1)) { go(ms + 150, () => this.f.classList.remove("hit")); go(ms + 380, () => this.f.classList.remove("on")); } }
      if (drag && n && n <= drag) go(ms, () => { const w = this.el.querySelector(".line").offsetWidth, [x, y] = this.spot(".line"); this.f.style.transform = `translate(${x - w / 2 + w * n / 4}px,${y}px)`; });
      if (drag && n === drag) { go(ms + 500, () => this.f.classList.remove("hit", "on")); }
    });
    if (count) this.el.querySelectorAll("[data-n]").forEach((b, i) => { const to = +b.dataset.n, t0 = at[i + 1]; for (let j = 0; j <= 12; j++) go(t0 + j * 55, () => { b.textContent = Math.round(to * j / 12); }); });
    go(end, () => done ? done() : this.play());
  }
  stop() { this.t.forEach(clearTimeout); this.t = []; this.f.classList.remove("on", "hit"); }
  rest() { if (!this.t.length) return; this.stop(); this.step(98); this.el.querySelectorAll("[data-n]").forEach((b) => { b.textContent = b.dataset.n; }); }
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
    films.forEach((f, n) => f.classList.toggle("on", n === k.v)); films[k.v].currentTime = 0; films[k.v].play()?.catch(() => {});
    [...talk.children].forEach((d, n) => timers.push(setTimeout(() => d.classList.add("in"), n ? 1300 + n * 180 : 250)));
    if (auto) timers.push(setTimeout(() => play((i + 1) % ASKS.length), 6500));
  };
  ASKS.forEach((k, i) => { const b = document.createElement("button"); b.type = "button"; b.textContent = k.q; b.onclick = () => { auto = false; talk.setAttribute("aria-live", "polite"); play(i); near(sec.querySelector(".phone")); }; box.append(b); });
  talk.removeAttribute("aria-live"); // only read out once someone asks
  seen(sec.querySelector(".phone"), (v) => v ? play(now) : stop(), { threshold: .3 });
})();
