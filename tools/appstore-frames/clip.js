// App Clip header image, 3:2 at 1800x1200, no alpha, no text. node tools/appstore-frames/clip.js . native/screenshots/clip-1.3/clip-header.jpg
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [,, repo, out] = process.argv;
const shot = (n) => 'data:image/png;base64,' + fs.readFileSync(path.join(repo, `native/screenshots/raw-1.2/${n}`)).toString('base64');
function phone(src, cx, top, pw, rot = 0) {
  const ph = Math.round(pw * 2868 / 1320), bez = Math.round(pw * 0.028), r = Math.round(pw * 0.161);
  return `<div class="phone" style="left:${cx - pw / 2 - bez}px;top:${top}px;width:${pw + bez * 2}px;height:${ph + bez * 2}px;border-radius:${r + bez}px;padding:${bez}px">
    <div class="screen" style="width:${pw}px;height:${ph}px;border-radius:${r}px"><img src="${src}">
    <div class="island" style="top:${Math.round(pw * 0.028)}px;width:${Math.round(pw * 0.30)}px;height:${Math.round(pw * 0.088)}px"></div></div></div>`;
}
const W = 1800, H = 1200;
const html = `<!doctype html><html><head><style>
*{margin:0;box-sizing:border-box}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;
  background:radial-gradient(90% 120% at 50% 0%, #8E0F1E 0%, #5A0812 52%, #2B0409 100%)}
.glow{position:absolute;left:50%;top:520px;width:1600px;height:1600px;transform:translate(-50%,-50%);background:radial-gradient(circle,rgba(255,120,90,.22),transparent 58%)}
.phone{position:absolute;background:linear-gradient(145deg,#3a3634,#121010 40%,#2a2624);
  box-shadow:0 0 0 3px rgba(255,255,255,.07),0 50px 100px rgba(0,0,0,.5),0 16px 32px rgba(0,0,0,.35)}
.screen{overflow:hidden;position:relative;background:#000}
.screen img{width:100%;height:100%;display:block}
.island{position:absolute;left:50%;transform:translateX(-50%);background:#000;border-radius:999px}
</style></head><body><div class="glow"></div>
${phone(shot('place-atlas-bar.png'), 420, 250, 440)}
${phone(shot('place-candlenut.png'), 1380, 250, 440)}
${phone(shot('05-place-burnt-ends.png'), 900, 110, 500)}
</body></html>`;
(async () => {
  const b = await chromium.launch();
  const pg = await b.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
  await pg.setContent(html, { waitUntil: 'load' });
  await pg.screenshot({ path: out, type: out.endsWith('.jpg') ? 'jpeg' : 'png', ...(out.endsWith('.jpg') ? { quality: 90 } : {}) });
  await b.close();
})();
