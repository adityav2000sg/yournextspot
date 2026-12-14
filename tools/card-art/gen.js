// Renders the Chili card art for every eating type: node gen.js <outDir> poster,strip,wide
// Then shrink each PNG with libimagequant (python: imagequant.quantize_pil_image, dithering 1.0, quality 70-95)
// and copy them to server/assets/pass/cards/. specs.js holds each type's finish; art.js draws it.
const { chromium } = require('playwright'); const fs = require('fs'); const path = require('path');
(async () => { const [,, outDir, kinds] = process.argv; fs.mkdirSync(outDir, { recursive: true });
const b = await chromium.launch(); const p = await b.newPage();
await p.goto('file://' + path.join(__dirname, 'gen.html')); await p.waitForFunction(() => document.title === 'done');
const logo = (f) => 'data:image/png;base64,' + fs.readFileSync(path.join(__dirname, '../../server/assets/pass', f)).toString('base64');
await p.evaluate((u) => setLogos(u), { light: logo('logo@3x.png'), dark: logo('logo-dark@3x.png') });
const keys = await p.evaluate(() => TYPES.map(t => t.key));
for (const k of keys) for (const kind of kinds.split(',')) for (const sc of (process.env.SCALES || "2,3").split(",").map(Number)) {
  const url = await p.evaluate(([k, kind, sc]) => render(k, kind, sc), [k, kind, sc]);
  fs.writeFileSync(`${outDir}/${k}-${kind}@${sc}x.png`, Buffer.from(url.split(',')[1], 'base64'));
}
await b.close(); })();
