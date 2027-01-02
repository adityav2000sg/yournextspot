/* One pinned phone, five scenes. A scene is on or off, so words are never half gone; only the shared table follows the scroll. */
(() => {
  const show = document.querySelector(".show"); if (!show) return;
  const $ = (q) => [...show.querySelectorAll(q)], root = document.documentElement, LOOK = ["", "", "light", "dark", ""];
  const AT = [0, .75, 2.05, 3.05, 4.25], CARD = 1.3; // where each scene starts, in screens; CARD is when the logged card slides up
  const parts = $("[data-in]"), up = show.querySelector(".up"), photo = show.querySelector(".photo");
  const clamp = (v) => Math.min(1, Math.max(0, v)), ease = (v) => 1 - (1 - v) ** 3;
  let now = -1;
  const move = () => {
    const r = show.getBoundingClientRect(), y = -r.top / innerHeight, s = Math.max(0, AT.findLastIndex((a) => y >= a));
    const below = r.bottom < innerHeight * .1;
    up.classList.toggle("on", y >= CARD && s === 1); up.classList.toggle("past", s > 1);
    const t = ease(clamp((y - AT[4]) / .5)); photo.style.setProperty("--t", t);
    root.classList.toggle("light", s === 2 && !below); root.classList.toggle("dark", s === 3 && !below);
    if (s === now) return; now = s; show.dataset.scene = s;
    for (const p of parts) if (p !== up) p.classList.toggle("on", p.dataset.in.split(" ").includes(String(s)));
    if (s === 3) play(0); else stop();
  };

  // Ask Chili: three questions, with the answers the app gives in its demo.
  const ASKS = [
    { q: "Where’s good for a negroni?", v: 0, a: ["t|Jigger & Pony", "n|Priya had the negroni and loved it.", "r|Native|Priya had the negroni and loved it"] },
    { q: "Is Den worth it?", v: 1, a: ["t|Yes, I’d go.", "n|Mei: “The fried chicken, in a takeaway box. Go.”"] },
    { q: "How many bars have I been to?", v: 0, a: ["t|3 bars", "r|Bar Benfiddich|Sun, Dec 27", "r|Attaboy|Wed, Dec 23", "r|Bar Termini|Wed, Nov 11"] },
  ];
  const talk = show.querySelector(".talk"), films = $(".ask video"), box = show.querySelector(".asks"); let timers = [];
  const stop = () => { timers.forEach(clearTimeout); timers = []; films.forEach((f) => f.pause()); };
  const play = (i, auto = true) => {
    stop(); const k = ASKS[i]; [...box.children].forEach((b, n) => b.setAttribute("aria-pressed", n === i));
    talk.replaceChildren(...[`q|${k.q}`, ...k.a].map((l) => { const [c, a, b] = l.split("|"), d = document.createElement("div"); d.className = c; if (b) { const e = document.createElement("b"), s = document.createElement("span"); e.textContent = a; s.textContent = b; d.append(e, s); } else d.textContent = a; return d; }));
    films.forEach((f, n) => f.classList.toggle("on", n === k.v)); films[k.v].currentTime = 0; films[k.v].play()?.catch(() => {});
    [...talk.children].forEach((d, n) => timers.push(setTimeout(() => d.classList.add("in"), n ? 1300 + n * 180 : 250)));
    if (auto) timers.push(setTimeout(() => play((i + 1) % ASKS.length), 5600));
  };
  ASKS.forEach((k, i) => { const b = document.createElement("button"); b.type = "button"; b.textContent = k.q; b.onclick = () => play(i, false); box.append(b); });

  let due = 0; addEventListener("scroll", () => { due ||= requestAnimationFrame(() => { due = 0; move(); }); }, { passive: true }); addEventListener("resize", move); move();
})();
