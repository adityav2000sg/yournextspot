// Draws the six backgrounds at 1320 x 2868: node make.js <outDir>   (needs Playwright). ribbon.js and finishes.js come from tools/card-art on main.
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
(async () => {
  const out = process.argv[2]; fs.mkdirSync(out, { recursive: true });
  const b = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  await Promise.all(['red', 'copper', 'wine', 'green', 'gold', 'rose'].map(async n => {
    const p = await b.newPage(); await p.goto('file://' + path.join(__dirname, 'index.html')); await p.waitForFunction(() => document.title === 'done');
    const u = await p.evaluate(n => draw(n, 3), n); fs.writeFileSync(path.join(out, n + '.png'), Buffer.from(u.split(',')[1], 'base64'));
  }));
  await b.close();
})();
