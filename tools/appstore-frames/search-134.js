// App Store search results artwork (3:2) for 1.3.4: one big phone. node tools/appstore-frames/search-134.js . docs/app-store/1.3.4
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [,, repo, out] = process.argv;
const d64 = (f, m) => `data:${m};base64,` + fs.readFileSync(path.join(repo, f)).toString('base64');
const font = d64('native/YourNextSpot/Resources/Fonts/BricolageDisplay-SemiBold.ttf', 'font/ttf');
const shot = (n) => d64(`native/screenshots/raw-1.3.4/${n}`, 'image/png');

function phone(src, cx, top, pw) {
  const ph = Math.round(pw * 2868 / 1320), bez = Math.round(pw * 0.028), r = Math.round(pw * 0.161);
  return `<div class="phone" style="left:${cx - pw / 2 - bez}px;top:${top}px;width:${pw + bez * 2}px;height:${ph + bez * 2}px;border-radius:${r + bez}px;padding:${bez}px">
    <div class="screen" style="width:${pw}px;height:${ph}px;border-radius:${r}px"><img src="${src}">
    <div class="island" style="top:${Math.round(pw * 0.028)}px;width:${Math.round(pw * 0.30)}px;height:${Math.round(pw * 0.088)}px"></div></div></div>`;
}
const base = (W, H, glowY, body) => `<!doctype html><html><head><style>
@font-face{font-family:Bric;src:url(${font})}
*{margin:0;box-sizing:border-box}
body{width:${W}px;height:${H}px;overflow:hidden;position:relative;font-family:Bric;
  background:radial-gradient(90% 120% at 50% 0%, #8E0F1E 0%, #5A0812 52%, #2B0409 100%)}
.glow{position:absolute;left:50%;top:${glowY}px;width:2600px;height:2600px;transform:translate(-50%,-50%);background:radial-gradient(circle,rgba(255,120,90,.22),transparent 58%)}
.phone{position:absolute;background:linear-gradient(145deg,#3a3634,#121010 40%,#2a2624);
  box-shadow:0 0 0 4px rgba(255,255,255,.07),0 80px 160px rgba(0,0,0,.5),0 24px 48px rgba(0,0,0,.35)}
.screen{overflow:hidden;position:relative;background:#000}
.screen img{width:100%;height:100%;display:block}
.island{position:absolute;left:50%;transform:translateX(-50%);background:#000;border-radius:999px}
h1{color:#FFF5EA;font-weight:600;letter-spacing:-0.025em;line-height:0.98;text-align:center}
p{color:rgba(255,245,234,.74);font-family:Inter,sans-serif;font-weight:400;text-align:center;letter-spacing:-0.01em}
.copy{position:absolute;left:0;right:0;display:flex;flex-direction:column;align-items:center}
</style></head><body><div class="glow"></div>${body}</body></html>`;

// 3840x2560. Art safe area 2168x1030 at (836,765): the headline and the top of the phone stay inside it.
const search = base(3840, 2560, 1280, `
  <div style="position:absolute;left:836px;top:765px;width:1120px;height:1030px;display:flex;flex-direction:column;justify-content:center">
    <h1 style="font-size:352px;text-align:left;white-space:nowrap;line-height:.94">Every<br>spot.<br>Logged.</h1>
  </div>
  ${phone(shot('home.png'), 2700, 250, 1260)}`);

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const b = await chromium.launch();
  const pg = await b.newPage({ viewport: { width: 3840, height: 2560 }, deviceScaleFactor: 1 });
  await pg.setContent(search, { waitUntil: 'load' }); await pg.evaluate(() => document.fonts.ready);
  await pg.screenshot({ path: path.join(out, 'search-3x2.png') });
  await b.close();
})();
