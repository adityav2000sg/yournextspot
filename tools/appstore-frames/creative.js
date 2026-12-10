// App Store header (21:9) and search results (3:2) artwork. node tools/appstore-frames/creative.js . native/screenshots/creative-1.2
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [,, repo, out] = process.argv;
const d64 = (f, m) => `data:${m};base64,` + fs.readFileSync(path.join(repo, f)).toString('base64');
const font = d64('native/YourNextSpot/Resources/Fonts/BricolageDisplay-SemiBold.ttf', 'font/ttf');
const shot = (n) => d64(`native/screenshots/raw-1.2/${n}`, 'image/png');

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

// Header 21:9, 3840x1646. Art safe area 1646x661 at (1097,493).
const header = base(3840, 1646, 820, `
  ${phone(shot('08-home.png'), 260, 640, 560)}
  ${phone(shot('05-place-burnt-ends.png'), 790, 300, 600)}
  ${phone(shot('place-atlas-bar.png'), 3050, 300, 600)}
  ${phone(shot('passport-coffee.png'), 3580, 640, 560)}
  <div class="copy" style="top:540px">
    <h1 style="font-size:212px">Never forget<br>a good spot.</h1>
    <p style="font-size:66px;margin-top:44px">Restaurants, cafés and bars, in any city.</p>
  </div>`);

// Search results 3:2, 3840x2560. Art safe area 2168x1030 at (836,765).
const pw = 600, gap = 84, row = 3 * (pw + 34) + 2 * gap, x0 = 1920 - row / 2 + (pw + 34) / 2;
const search = base(3840, 2560, 1000, `
  <div class="copy" style="top:790px">
    <h1 style="font-size:176px">Every spot. Logged.</h1>
  </div>
  ${phone(shot('place-atlas-bar.png'), x0, 1030, pw)}
  ${phone(shot('06-log-burnt-ends.png'), x0 + pw + 34 + gap, 985, pw)}
  ${phone(shot('08b-home-scrolled.png'), x0 + 2 * (pw + 34 + gap), 1030, pw)}`);

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const b = await chromium.launch();
  for (const [name, html, W, H] of [['header-21x9.png', header, 3840, 1646], ['search-3x2.png', search, 3840, 2560]]) {
    const pg = await b.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
    await pg.setContent(html, { waitUntil: 'load' }); await pg.evaluate(() => document.fonts.ready);
    await pg.screenshot({ path: path.join(out, name) }); await pg.close();
  }
  await b.close();
})();
