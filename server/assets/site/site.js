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

/* ---------- The phones ----------
   Everything in them is the app itself. A screen is one or more real pictures, each with the line that goes under the
   phone (data-say), or a recording: <video data-say="0|First line;3.2|Next line">, the numbers being seconds into it.
   Only the phone nearest the middle of the window plays. */
const HOLD = 4200; // how long a picture stays when there's another to come
class Demo {
  constructor(scr, cap) {
    this.el = scr; this.cap = cap; this.shots = [...scr.children]; this.t = []; this.at = 0;
    const v = this.film = scr.querySelector("video");
    if (v) { v.muted = true; if (still) v.poster = v.poster.replace("-first", ""); this.lines = v.dataset.say.split(";").map((l) => { const n = l.indexOf("|"); return [+l.slice(0, n), l.slice(n + 1)]; }); v.addEventListener("timeupdate", () => this.say(this.lines.findLast(([s]) => v.currentTime >= s)?.[1])); v.addEventListener("ended", () => this.go(1400, () => this.end())); }
    this.show(still ? this.shots.length - 1 : 0);
  }
  say(text) { if (!text || !this.el.classList.contains("on") || this.cap.dataset.now === text) return; this.cap.dataset.now = text; this.cap.classList.add("off"); clearTimeout(this.cap.t); this.cap.t = setTimeout(() => { this.cap.textContent = text; this.cap.classList.remove("off"); }, this.cap.textContent ? 200 : 0); }
  show(n) { this.at = n; this.shots.forEach((e, i) => e.classList.toggle("on", i === n)); this.say(this.film ? this.lines[0][1] : this.shots[n].dataset.say); }
  go(ms, fn) { this.t.push(setTimeout(fn, ms)); }
  end() { if (this.done) this.done(); else if (this.film || this.shots.length > 1) this.play(); }
  play(done) {
    this.stop(); this.done = done; this.show(still ? this.shots.length - 1 : 0); if (still) return;
    if (this.film) { this.film.currentTime = 0; this.film.play().catch(() => {}); return; }
    for (let n = 1; n < this.shots.length; n++) this.go(HOLD * n, () => this.show(n));
    this.go(HOLD * this.shots.length, () => this.end());
  }
  stop() { this.t.forEach(clearTimeout); this.t = []; this.film?.pause(); }
  rest() { this.stop(); }
}

const phones = [];
document.querySelectorAll(".phone").forEach((p) => {
  const cap = document.createElement("p"); cap.className = "cap"; p.append(cap);
  const demos = [...p.querySelectorAll("[data-scene]")].map((s, i) => { s.classList.toggle("on", !i); return new Demo(s, cap); }); if (!demos.length) return;
  const o = { p, demos, now: 0, show(n) { if (n !== this.now) demos[this.now].rest(); this.now = n; demos.forEach((d, i) => d.el.classList.toggle("on", i === n)); demos[n].show(still ? demos[n].shots.length - 1 : 0); }, play() { demos[this.now].play(this.next); }, rest() { demos[this.now].rest(); } };
  phones.push(o); p.addEventListener("click", () => { if (live === o) o.play(); });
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
  const c = document.querySelector(".cost"); c.querySelector("b").textContent = b.dataset.sum; c.querySelector("span").textContent = b.dataset.per; c.querySelector(".note").textContent = b.dataset.note;
}; });
