/* As you move along the table: the cutlery closes in on the phone, and the phone shows what the words beside it say. */
(() => {
  const meal = document.querySelector(".meal"), cut = document.querySelector(".cutlery"), parts = [...meal.querySelectorAll("section")], phone = document.querySelector(".phone div"), words = [...meal.querySelectorAll(".words")], shots = [...document.querySelectorAll(".phone img")];
  const at = () => {
    const h = innerHeight, r = meal.getBoundingClientRect(), i = Math.max(0, parts.findLastIndex((p) => p.getBoundingClientRect().top < h * .5));
    cut.style.setProperty("--in", Math.min(1, Math.max(0, 1 - r.top / h * 1.4)).toFixed(3));
    // On a small screen the words pass behind the phone, so they fade before they reach it.
    const edge = phone.getBoundingClientRect().bottom, small = matchMedia("(max-width:800px),(max-width:1100px) and (orientation:portrait)").matches;
    words.forEach((w) => { w.style.opacity = small ? Math.min(1, Math.max(0, (w.getBoundingClientRect().top - edge + 10) / 50)) : ""; });
    shots.forEach((s, k) => s.classList.toggle("on", k === i));
  };
  let due = 0; addEventListener("scroll", () => { due ||= requestAnimationFrame(() => { due = 0; at(); }); }, { passive: true }); addEventListener("resize", at); at();
})();
