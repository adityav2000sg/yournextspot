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
    .t-foot { position: absolute; left: 50%; transform: translateX(-50%); white-space: nowrap; font: 600 13px/18px Roboto, sans-serif; }
    .t-go { display: flex; align-items: center; justify-content: center; border-radius: 50%; box-sizing: border-box; border: 2px solid #fff; }`;
  document.head.appendChild(css);
  const marks = new Map(), lines = new Map();
  const el = (c, s) => { const d = document.createElement("div"); d.className = c; Object.assign(d.style, s || {}); return d; };
  const at = (p) => new mapkit.Coordinate(p[0], p[1]);

  const glyphs = {
    calendar: "M19 4h-1V2h-2v2H8V2H6v2H5c-1.1 0-2 .9-2 2v14c0 1.1.9 2 2 2h14c1.1 0 2-.9 2-2V6c0-1.1-.9-2-2-2zm0 16H5V9h14v11z",
    bed: "M7 13c1.66 0 3-1.34 3-3S8.66 7 7 7s-3 1.34-3 3 1.34 3 3 3zm12-6h-8v7H3V5H1v15h2v-3h18v3h2v-9c0-2.21-1.79-4-4-4z",
  };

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
    box.style.position = "relative"; box.appendChild(i);
    if (m.glyph) {
      const g = el("", { position: "absolute", left: m.head / 2 + "px", top: m.above + "px", width: m.head + "px", height: m.head + "px", display: "flex", alignItems: "center", justifyContent: "center" });
      g.innerHTML = `<svg width="${m.head * .46}" height="${m.head * .46}" viewBox="0 0 24 24" fill="#1E1A16"><path d="${glyphs[m.glyph]}"/></svg>`; box.appendChild(g);
    }
    if (m.name) {
      const n = el("t-foot", { top: m.h - m.below + "px", color: m.ink, textShadow: `0 0 3px ${m.ground}, 0 0 3px ${m.ground}, 0 0 2px ${m.ground}` }); n.textContent = m.name; box.appendChild(n);
    }
    return land(box);
  }

  // Lines need a part of MapKit JS that Home's map doesn't load.
  let last = null, asked = false;
  const lined = () => {
    if (mapkit.PolylineOverlay) return true;
    if (!asked) { asked = true; mapkit.addEventListener("load", () => { if (last && mapkit.PolylineOverlay) window.chiliTrip.set(last); }); mapkit.load(["overlays"]); }
    return false;
  };

  let found = [];
  const say = (n, v) => bridge.results(n, JSON.stringify(v));
  const spot = (p) => ({ id: p.id || null, name: p.name || "", lat: p.coordinate.latitude, lng: p.coordinate.longitude, address: p.formattedAddress || "",
    city: p.locality || p.subAdministrativeArea || "", country: p.countryCode || "", region: p.administrativeArea || "" });

  window.chiliTrip = {
    // Towns and cities while typing, and then the one picked.
    cities: (n, text) => later(() => {
      const o = { language: bridge.language(), includePointsOfInterest: false, includeQueries: false, includeAddresses: true };
      if (mapkit.AddressFilter) o.addressFilter = mapkit.AddressFilter.including([mapkit.AddressCategory.Locality, mapkit.AddressCategory.AdministrativeArea]);
      new mapkit.Search(o).autocomplete(text, (err, data) => {
        if (err) return say(n, []);
        found = (data.results || []).slice(0, 8);
        say(n, found.map((r) => ({ lines: r.displayLines || [], lat: r.coordinate ? r.coordinate.latitude : null, lng: r.coordinate ? r.coordinate.longitude : null })));
      });
    }),
    city: (n, i) => later(() => {
      if (!found[i]) return say(n, []);
      new mapkit.Search({ language: bridge.language() }).search(found[i], (err, data) => say(n, err ? [] : (data.places || []).slice(0, 1).map(spot)));
    }),
    // A hotel, a place or a street around a city.
    find: (n, text, lat, lng, span) => later(() => {
      const o = { language: bridge.language(), includeAddresses: true };
      if (span > 0) o.region = region(lat, lng, span, span);
      new mapkit.Search(o).search(text, (err, data) => say(n, err ? [] : (data.places || []).slice(0, 8).map(spot)));
    }),
    set: (s) => later(() => {
      last = s;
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
      if (!s.lines.length && !lines.size) return;
      if (!lined()) return;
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
