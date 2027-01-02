/* Three small things: the handwriting on the first screen, the phone beside the steps, and Ask Chili. */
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

(() => {
  const imgs = [...document.querySelectorAll(".stay .scr img")];
  const steps = [...document.querySelectorAll(".how li")];
  const pick = () => { const n = Math.max(0, steps.findLastIndex((li) => li.getBoundingClientRect().top < innerHeight * .5)); imgs.forEach((m, k) => m.classList.toggle("on", k === n)); };
  steps.forEach((li) => seen(li, pick, { rootMargin: "-50% 0px -49% 0px" })); addEventListener("load", pick);
})();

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
    talk.replaceChildren(...[`q|${k.q}`, ...k.a].map((l) => { const [c, a, b] = l.split("|"), d = document.createElement("div"); d.className = c; if (b) { const e = document.createElement("b"), s = document.createElement("span"); e.textContent = a; s.textContent = b; d.append(e, s); } else d.textContent = a; return d; }));
    films.forEach((f, n) => f.classList.toggle("on", n === k.v)); films[k.v].currentTime = 0; films[k.v].play()?.catch(() => {});
    [...talk.children].forEach((d, n) => timers.push(setTimeout(() => d.classList.add("in"), n ? 1300 + n * 180 : 250)));
    if (auto) timers.push(setTimeout(() => play((i + 1) % ASKS.length), 6500));
  };
  ASKS.forEach((k, i) => { const b = document.createElement("button"); b.type = "button"; b.textContent = k.q; b.onclick = () => { auto = false; talk.setAttribute("aria-live", "polite"); play(i); sec.querySelector(".phone").scrollIntoView({ block: "nearest", behavior: still ? "auto" : "smooth" }); }; box.append(b); });
  talk.removeAttribute("aria-live"); // only read out once someone asks
  seen(sec.querySelector(".phone"), (v) => v ? play(now) : stop(), { threshold: .3 });
})();
