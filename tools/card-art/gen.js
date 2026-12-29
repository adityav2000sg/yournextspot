// Everything is drawn at 8x and brought down by shrink.py, so edges stay clean on the largest iPhone.
// Draws the Chili card art for every eating type and First Edition: node gen.js <outDir> card,cardpro,poster,strip,hero,herolight
// Then python3 shrink.py <outDir> ../../server/assets/pass/cards-2, and the *-card files go in the app's Assets (Cards). finishes.js holds the colours, ribbon.js draws the C.
const { chromium } = require('playwright'); const fs = require('fs'); const path = require('path');
(async () => { const [,, outDir, kinds] = process.argv; fs.mkdirSync(outDir, { recursive: true });
const b = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] }); const p = await b.newPage();
await p.goto('file://' + path.join(__dirname, 'gen.html')); await p.waitForFunction(() => document.title === 'done');
const keys = await p.evaluate(() => F.map(t => t.key)), pro = await p.evaluate(() => Object.keys(PRO));
for (const k of keys) for (const kind of kinds.split(',')) {
  if (kind === 'cardpro' && !pro.includes(k)) continue;   // First Edition is solid already
  const url = await p.evaluate(([k, kind]) => render(k, kind, 8), [k, kind]);
  fs.writeFileSync(`${outDir}/${k}-${kind}.png`, Buffer.from(url.split(',')[1], 'base64'));
}
await b.close(); })();
