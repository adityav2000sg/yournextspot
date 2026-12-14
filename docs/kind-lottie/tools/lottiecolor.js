// Usage: node lottiecolor.js list anim.json
//        node lottiecolor.js apply anim.json map.json out.json
// map.json: {"#rrggbb": "#rrggbb", ...}  (unlisted colours stay)
const fs = require('fs');
const [,, cmd, inp, mapf, outp] = process.argv;
const j = JSON.parse(fs.readFileSync(inp, 'utf8'));
const to255 = v => Math.round((v > 1.0001 ? v : v * 255));
const hex = a => '#' + a.slice(0, 3).map(v => Math.max(0, Math.min(255, to255(v))).toString(16).padStart(2, '0')).join('');
const fromHex = (h, scale255) => { const n = parseInt(h.slice(1), 16); const r = [(n >> 16) & 255, (n >> 8) & 255, n & 255]; return scale255 ? r : r.map(v => +(v / 255).toFixed(4)); };
const counts = {};
const map = mapf && cmd === 'apply' ? JSON.parse(fs.readFileSync(mapf, 'utf8')) : {};
const lc = Object.fromEntries(Object.entries(map).map(([k, v]) => [k.toLowerCase(), v]));
function touchArr(arr, where) {
  if (!Array.isArray(arr) || arr.length < 3 || typeof arr[0] !== 'number') return;
  const is255 = arr.slice(0, 3).some(v => v > 1.0001);
  const h = hex(arr);
  counts[h] = counts[h] || { n: 0, where: new Set() };
  counts[h].n++; counts[h].where.add(where);
  if (lc[h]) { const nv = fromHex(lc[h], is255); arr[0] = nv[0]; arr[1] = nv[1]; arr[2] = nv[2]; }
}
function touchProp(c, where) {
  if (!c) return;
  if (c.a === 1 && Array.isArray(c.k)) { for (const kf of c.k) { if (kf.s) touchArr(kf.s, where); if (kf.e) touchArr(kf.e, where); } }
  else touchArr(c.k, where);
}
function touchGrad(g, where) {
  if (!g || !g.k) return; const p = g.p;
  const doArr = a => { for (let i = 0; i < p; i++) { const sub = a.slice(i * 4 + 1, i * 4 + 4); const before = sub.slice(); touchArr(sub, where + ':grad'); a[i * 4 + 1] = sub[0]; a[i * 4 + 2] = sub[1]; a[i * 4 + 3] = sub[2]; } };
  if (g.k.a === 1) { for (const kf of g.k.k) { if (kf.s) doArr(kf.s); if (kf.e) doArr(kf.e); } } else doArr(g.k.k);
}
function walkShapes(items, where) {
  for (const it of items || []) {
    const w = where + '/' + (it.nm || it.ty);
    if (it.ty === 'fl' || it.ty === 'st') touchProp(it.c, w);
    if (it.ty === 'gf' || it.ty === 'gs') touchGrad(it.g, w);
    if (it.it) walkShapes(it.it, w);
  }
}
function walkLayers(layers, where) {
  for (const L of layers || []) {
    const w = where + '/' + (L.nm || ('L' + L.ind));
    if (L.ty === 1 && L.sc) {
      const h = L.sc.toLowerCase(); counts[h] = counts[h] || { n: 0, where: new Set() }; counts[h].n++; counts[h].where.add(w + ':solid');
      if (lc[h]) L.sc = lc[h];
    }
    if (L.shapes) walkShapes(L.shapes, w);
    if (L.ef) for (const e of L.ef) for (const v of e.ef || []) if (v.ty === 2 && v.v) touchProp(v.v, w + ':fx');
  }
}
walkLayers(j.layers, '');
for (const a of j.assets || []) if (a.layers) walkLayers(a.layers, 'asset:' + a.id);
if (cmd === 'list') {
  const rows = Object.entries(counts).sort((a, b) => b[1].n - a[1].n);
  for (const [h, v] of rows) console.log(h, v.n, [...v.where].slice(0, 3).join(' | ').slice(0, 140));
  console.log('w', j.w, 'h', j.h, 'fr', j.fr, 'ip', j.ip, 'op', j.op, 'layers', j.layers.length, 'assets', (j.assets || []).length, 'text', JSON.stringify(j).includes('"ty":5'));
} else if (cmd === 'apply') {
  fs.writeFileSync(outp, JSON.stringify(j));
  console.log('wrote', outp);
}
