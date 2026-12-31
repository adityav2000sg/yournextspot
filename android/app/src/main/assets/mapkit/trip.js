// Chili's trips on Apple's web map: dots that land, pins that stand up, a city's outline, the way to the next city, and
// names under the cities. Loaded by TripStage.kt into map.html, which makes the map. Kotlin sends the whole picture each
// time; what's already there stays, so nothing lands twice.
(() => {
  if (window.chiliTrip) return;
  const css = document.createElement("style");
  css.textContent = `
    .t-land { animation: t-land .45s cubic-bezier(.3,1.35,.5,1) both; transform-origin: 50% 100%; }
    @keyframes t-land { from { transform: translateY(-18px) scale(.2); opacity: 0; } to { transform: none; opacity: 1; } }
    .t-dot { width: 12px; height: 12px; border-radius: 6px; box-sizing: border-box; border: 1.5px solid #fff; }
    .t-fade { transition: opacity .22s ease-out; }
    .t-hit { display: flex; align-items: center; justify-content: center; }
    .t-stop { position: relative; width: 16px; height: 16px; border-radius: 8px; box-sizing: border-box; border: 2.5px solid #fff; }
    .t-pulse { animation: t-pulse .8s ease-in-out infinite alternate; }
    @keyframes t-pulse { from { transform: scale(1); } to { transform: scale(1.35); } }
    .t-name { position: absolute; top: 22px; left: 50%; transform: translateX(-50%); white-space: nowrap; font: 600 15px/18px Roboto, sans-serif; padding: 4px 12px; border-radius: 99px; }
    .t-pin { display: block; transform-origin: 50% calc(100% - 8px); transition: transform .35s cubic-bezier(.34,1.4,.64,1); }
    .t-go { display: flex; align-items: center; justify-content: center; border-radius: 50%; box-sizing: border-box; border: 2px solid #fff; }`;
  document.head.appendChild(css);
  const marks = new Map(), lines = new Map();
  const el = (c, s) => { const d = document.createElement("div"); d.className = c; Object.assign(d.style, s || {}); return d; };
  const at = (p) => new mapkit.Coordinate(p[0], p[1]);

  function make(m) {
    const land = (e) => { if (m.wait >= 0) { e.classList.add("t-land"); e.style.animationDelay = m.wait + "ms"; } return e; };
    if (m.kind === "dot") {
      const hit = el("t-hit t-fade", { width: (m.tap ? 44 : 12) + "px", height: (m.tap ? 44 : 12) + "px" });
      hit.appendChild(land(el("t-dot", { background: m.color }))); return hit;
    }
    if (m.kind === "stop") {
      const s = el("t-stop", m.there ? { background: m.color, borderColor: "#fff" } : { background: "#fff", borderColor: m.color });
      const box = el("t-hit", { width: "44px", height: "44px" }); const inner = el(""); inner.style.position = "relative";
      if (m.pulse) s.classList.add("t-pulse");
      inner.appendChild(s);
      if (m.name) { const n = el("t-name", { background: m.ground, color: m.ink }); n.textContent = m.name; inner.appendChild(n); }
      box.appendChild(inner); return box;
    }
    if (m.kind === "go") {
      const g = el("t-go", { width: m.w + "px", height: m.w + "px", background: m.color });
      if (m.plane) { g.innerHTML = '<svg width="18" height="18" viewBox="0 0 24 24" fill="#fff"><path d="M22 12c0 .8-.9 1.5-2 1.5h-5.2L9.6 21H7.4l2.6-7.5H5.6L4 15.5H2.4L3.5 12 2.4 8.5H4l1.6 2H10L7.4 3h2.2l5.2 7.5H20c1.1 0 2 .7 2 1.5z"/></svg>'; g.firstChild.style.transform = `rotate(${m.turn}rad)`; }
      return g;
    }
    const box = el("t-land-box"); const i = document.createElement("img");
    i.className = "t-pin"; i.src = m.art; i.width = m.w; i.height = m.h; i.alt = ""; if (m.on) i.style.transform = "scale(1.2)";
    box.appendChild(i); return land(box);
  }

  window.chiliTrip = {
    set: (s) => later(() => {
      const seen = new Set();
      s.marks.forEach((m) => {
        seen.add(m.id);
        const old = marks.get(m.id);
        if (old && old.sig === m.sig) {
          if (old.m.hid !== m.hid && old.node) old.node.style.opacity = m.hid ? 0 : 1;
          if (old.m.at[0] !== m.at[0] || old.m.at[1] !== m.at[1]) old.a.coordinate = at(m.at);
          if (old.m.on !== m.on && old.node) { const i = old.node.querySelector("img"); if (i) i.style.transform = m.on ? "scale(1.2)" : ""; old.a.displayPriority = 1000; }
          if (m.kind === "go" && old.node && old.node.firstChild) old.node.firstChild.style.transform = `rotate(${m.turn}rad)`;
          old.m = m; return;
        }
        if (old) map.removeAnnotation(old.a);
        const o = { sig: m.sig, m, node: null };
        const foot = m.kind === "pin" ? m.below : -(m.kind === "dot" ? (m.tap ? 22 : 6) : m.kind === "go" ? m.w / 2 : 22);
        o.a = new mapkit.Annotation(at(m.at), () => { o.node = make(o.m); if (o.m.hid) o.node.style.opacity = 0; return o.node; },
          { data: { id: m.tap || "" }, enabled: !!m.tap, calloutEnabled: false, animates: false, title: m.label || "", displayPriority: 1000,
            anchorOffset: new DOMPoint(0, foot) });
        marks.set(m.id, o); map.addAnnotation(o.a);
      });
      [...marks.keys()].filter((k) => !seen.has(k)).forEach((k) => { map.removeAnnotation(marks.get(k).a); marks.delete(k); });
      const drawn = new Set();
      s.lines.forEach((l) => {
        drawn.add(l.id);
        const old = lines.get(l.id);
        if (old && old.sig === l.sig && old.n === l.n) { if (old.alpha !== l.alpha) { old.o.style.strokeOpacity = l.alpha; old.alpha = l.alpha; } return; }
        const pts = l.points.slice(0, l.n).map(at);
        if (old && old.sig === l.sig) { old.o.points = pts; old.n = l.n; if (old.alpha !== l.alpha) { old.o.style.strokeOpacity = l.alpha; old.alpha = l.alpha; } return; }
        if (old) map.removeOverlay(old.o);
        const o = l.fill
          ? new mapkit.PolygonOverlay(l.points.map(at), { enabled: false, style: new mapkit.Style({ lineWidth: 0, strokeOpacity: 0, fillColor: l.color, fillOpacity: l.alpha }) })
          : new mapkit.PolylineOverlay(pts, { enabled: false, style: new mapkit.Style({ lineWidth: l.width, lineCap: "round", lineJoin: "round", strokeColor: l.color, strokeOpacity: l.alpha, lineDash: l.dash || [] }) });
        lines.set(l.id, { o, sig: l.sig, n: l.n, alpha: l.alpha }); map.addOverlay(o);
      });
      [...lines.keys()].filter((k) => !drawn.has(k)).forEach((k) => { map.removeOverlay(lines.get(k).o); lines.delete(k); });
    }),
    // x, y, w, h in the world's own units, 0 to 1.
    rect: (x, y, w, h, moves) => later(() => map.setVisibleMapRectAnimated(new mapkit.MapRect(x, y, w, h), !!moves)),
    // move: a finger drags it. zoom: two fingers. On a page only two do anything, so one still scrolls the page.
    hands: (move, zoom) => later(() => {
      map.isScrollEnabled = move; map.isZoomEnabled = zoom; map.isRotationEnabled = false; map.showsPointsOfInterest = false;
      if (!move) map.element.style.touchAction = "pan-y";
    }),
  };
})();
