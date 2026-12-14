// Renders three 1080x1920 Instagram story invite cards for Chili (mockups for Boss).
const { chromium } = require('playwright');
const path = require('path');
const D = __dirname;
const f = (p) => 'file://' + path.join(D, p);

const fonts = `
@font-face{font-family:Bric;src:url(${f('bricolage-semibold.ttf')});}
${[400, 500, 600, 700].map((w) => `@font-face{font-family:Inter;font-weight:${w};src:url(${f(`node_modules/@fontsource/inter/files/inter-latin-${w}-normal.woff2`)});}`).join('\n')}`;

const grain = `url("data:image/svg+xml;utf8,${encodeURIComponent(`<svg xmlns='http://www.w3.org/2000/svg' width='300' height='300'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='.9' numOctaves='3' stitchTiles='stitch'/><feColorMatrix values='0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0 0 0 .55 0'/></filter><rect width='100%' height='100%' filter='url(%23n)'/></svg>`)}")`;

const base = (plate, ink) => `${fonts}
*{margin:0;padding:0;box-sizing:border-box}
body{width:1080px;height:1920px;overflow:hidden;position:relative;background:${plate};color:${ink};font-family:Inter;-webkit-font-smoothing:antialiased}
.blob{position:absolute;border-radius:50%;filter:blur(150px)}
.grain{position:absolute;inset:0;background:${grain};opacity:.07;mix-blend-mode:overlay;pointer-events:none;z-index:50}
.safe{position:absolute;left:80px;right:80px;top:260px;bottom:360px;z-index:5}
.who{position:absolute;top:44px;left:0;right:0;display:flex;align-items:center;justify-content:center;gap:18px;font:600 30px Inter;letter-spacing:-.2px;opacity:.78}
.who img{width:60px;height:60px;border-radius:14px;box-shadow:0 6px 18px rgba(0,0,0,.35)}
.glass{background:linear-gradient(180deg,rgba(255,255,255,.13),rgba(255,255,255,.06));border:1.5px solid rgba(255,255,255,.16);
  box-shadow:inset 0 1.5px 0 rgba(255,255,255,.22),0 30px 60px rgba(0,0,0,.28);backdrop-filter:blur(40px) saturate(170%);-webkit-backdrop-filter:blur(40px) saturate(170%)}
.stats{position:absolute;left:0;right:0;display:flex;justify-content:center;gap:16px}
.stat{padding:16px 28px;border-radius:999px;font:600 30px Inter;letter-spacing:-.3px}
.stat b{font-family:Bric;font-weight:600;font-size:34px;margin-right:8px}
.cta{position:absolute;left:0;right:0;bottom:24px;height:150px;border-radius:40px;display:flex;align-items:center;padding:0 30px 0 26px;gap:24px}
.cta .ic{width:98px;height:98px;border-radius:23px;box-shadow:0 8px 22px rgba(0,0,0,.35)}
.cta .tx{flex:1;display:flex;flex-direction:column;gap:6px}
.cta .tx b{font:600 38px Bric;letter-spacing:-.6px}
.cta .tx span{font:500 24px Inter;opacity:.66;letter-spacing:-.1px}
.cta .code{display:flex;flex-direction:column;align-items:flex-end;gap:4px}
.cta .code span{font:500 22px Inter;opacity:.62}
.cta .code b{font:600 44px Bric;letter-spacing:-.4px}
h1{font-family:Bric;font-weight:600;letter-spacing:-.04em;line-height:.98;text-align:center}
.sub{text-wrap:balance;font:500 34px/1.34 Inter;letter-spacing:-.3px;text-align:center;opacity:.72}
`;

const who = `<div class="who"><img src="${f('icon.png')}">Aditya on Chili</div>`;
const cta = (title, line) => `<div class="cta glass"><img class="ic" src="${f('icon.png')}">
  <div class="tx"><b>${title}</b><span>${line}</span></div>
  <div class="code"><span>Add me</span><b>ADITYA83</b></div></div>`;
const stats = (top) => `<div class="stats" style="top:${top}px">
  <div class="stat glass"><b>26</b>spots</div><div class="stat glass"><b>5</b>cities</div><div class="stat glass"><b>3</b>countries</div></div>`;

// A. Your eating type: the person's own lit Chili card is the hero.
const typeCard = `<!doctype html><html><head><style>${base('#150206', '#FFF0E8')}
.kicker{font:600 36px Inter;letter-spacing:-.3px;text-align:center;opacity:.7;margin-top:0}
.card{position:absolute;left:50px;right:50px;top:430px;height:516px;border-radius:46px;overflow:hidden;
  box-shadow:0 70px 140px rgba(255,61,127,.30),0 24px 50px rgba(0,0,0,.55),inset 0 0 0 1.5px rgba(255,255,255,.12)}
.card img{width:100%;height:100%;object-fit:cover;display:block}
.card .nm{position:absolute;left:44px;bottom:38px;display:flex;flex-direction:column;gap:4px}
.card .nm b{font:600 34px Inter;letter-spacing:-.3px;color:#FFF0E8}
.card .nm span{font:500 24px Inter;color:rgb(240,160,150)}
.card .mk{position:absolute;left:44px;top:38px;font:600 30px Bric;color:#FFF0E8;opacity:.9;letter-spacing:-.4px}
.sheen{position:absolute;inset:0;background:linear-gradient(115deg,rgba(255,255,255,0) 35%,rgba(255,255,255,.10) 48%,rgba(255,255,255,0) 60%)}
</style></head><body>
<div class="blob" style="width:900px;height:900px;left:420px;top:240px;background:#FF2F74;opacity:.55"></div>
<div class="blob" style="width:760px;height:760px;left:-260px;top:820px;background:#FFAA3C;opacity:.34"></div>
<div class="blob" style="width:1000px;height:800px;left:60px;top:1400px;background:#6E0A2A;opacity:.7"></div>
<div class="safe">
  <div style="position:absolute;top:70px;left:0;right:0">
    <div class="kicker">Aditya is</div>
    <h1 style="font-size:110px;margin-top:14px">The Cocktail Scout</h1>
    <p class="sub" style="margin:20px auto 0;max-width:760px">You know the bartender's name and the off-menu drink.</p>
  </div>
  <div class="card"><img src="${f('cocktail-wide@3x.png')}"><div class="sheen"></div>
    <div class="mk">chili</div>
    <div class="nm"><b>Aditya</b><span>Negroni</span></div></div>
  ${stats(1000)}
  ${cta("What's your type?", 'Get Chili free on the App Store')}
</div><div class="grain"></div></body></html>`;

// B. Taste match challenge: a big glowing "?%" between you and them.
const taste = `<!doctype html><html><head><style>${base('#160706', '#FFF5EA')}
.av{position:absolute;top:390px;width:210px;height:210px;border-radius:50%;display:flex;align-items:center;justify-content:center}
.me{left:110px;background:radial-gradient(circle at 35% 30%,#FF8A5C,#C21E2B 60%,#6B0F1F);box-shadow:0 0 0 8px rgba(255,245,234,.92),0 30px 70px rgba(229,67,45,.5)}
.me b{font:600 108px Bric;color:#FFF5EA;letter-spacing:-.04em}
.you{right:110px;border:5px dashed rgba(255,245,234,.55);background:rgba(255,255,255,.06);backdrop-filter:blur(30px)}
.you b{font:600 46px Bric;color:rgba(255,245,234,.85)}
.link{position:absolute;top:492px;left:350px;right:350px;height:6px;border-radius:3px;background:linear-gradient(90deg,#FFB020,#FF5A3C);box-shadow:0 0 24px #FF7A3C,0 0 60px rgba(255,122,60,.6)}
.pct{position:absolute;top:610px;left:0;right:0;text-align:center;font:600 290px Bric;letter-spacing:-.06em;line-height:1;
  background:linear-gradient(180deg,#FFE2B0 0%,#FFB020 38%,#FF4A2E 100%);-webkit-background-clip:text;color:transparent;filter:drop-shadow(0 20px 60px rgba(255,90,40,.45))}
.lbl{position:absolute;top:735px;left:0;right:0;text-align:center}
</style></head><body>
<div class="blob" style="width:900px;height:900px;left:-200px;top:300px;background:#E5432D;opacity:.55"></div>
<div class="blob" style="width:800px;height:800px;left:520px;top:760px;background:#FFB020;opacity:.4"></div>
<div class="blob" style="width:1100px;height:800px;left:-60px;top:1450px;background:#6B0F1F;opacity:.75"></div>
<div class="safe">${who}
  <h1 style="position:absolute;top:140px;left:0;right:0;font-size:92px">How close is your<br>taste to mine?</h1>
  <div class="av me"><b>A</b></div><div class="link"></div><div class="av you"><b>You</b></div>
  <div class="pct">?%</div>
  <p class="sub" style="position:absolute;top:918px;left:60px;right:60px">Add me, rate a few spots, and Chili works out our match.</p>
  ${stats(1030)}
  ${cta('Find out on Chili', 'Free on the App Store')}
</div><div class="grain"></div></body></html>`;

// C. Steal my list: top 3 clear, the rest blurred behind "add me".
const rows = [
  ['Atlas Coffeehouse', 'Café', '#F2A93B', 'Obsessed'],
  ['Burnt Ends', 'Restaurant', '#FF6B5E', 'Obsessed'],
  ['Jigger & Pony', 'Bar', '#B6F03C', 'Would go back'],
  ['Odette', 'Restaurant', '#FF6B5E', 'Obsessed'],
  ['Tippling Club', 'Bar', '#B6F03C', 'Would go back'],
];
const rowHtml = rows.map(([n, k, c, v], i) => `<div class="row${i > 2 ? ' locked' : ''}">
  <div class="n">${i + 1}</div><div class="nm"><b>${n}</b><span><i style="background:${c}"></i>${k}</span></div>
  <div class="v${v === 'Obsessed' ? ' hot' : ''}">${v}</div></div>`).join('');
const list = `<!doctype html><html><head><style>${base('#1A0B03', '#FFF4E6')}
.list{position:absolute;top:410px;left:0;right:0;border-radius:44px;padding:14px 36px;overflow:hidden}
.row{display:flex;align-items:center;gap:26px;height:106px;border-bottom:1.5px solid rgba(255,255,255,.09)}
.row:last-child{border-bottom:0}
.row .n{width:44px;font:600 46px Bric;opacity:.55;letter-spacing:-.04em}
.row .nm{flex:1;display:flex;flex-direction:column;gap:6px}
.row .nm b{font:600 36px Inter;letter-spacing:-.5px}
.row .nm span{font:500 24px Inter;opacity:.62;display:flex;align-items:center;gap:10px}
.row .nm i{width:12px;height:12px;border-radius:50%;display:inline-block}
.row .v{font:600 26px Inter;opacity:.7}
.row .v.hot{color:#FF7A66;opacity:1}
.row.locked{filter:blur(14px);opacity:.75}
.lock{position:absolute;left:50%;transform:translateX(-50%);top:798px;padding:20px 34px;border-radius:999px;font:600 30px Inter;letter-spacing:-.3px;white-space:nowrap;z-index:6}
</style></head><body>
<div class="blob" style="width:900px;height:900px;left:380px;top:120px;background:#F2A93B;opacity:.5"></div>
<div class="blob" style="width:800px;height:800px;left:-300px;top:860px;background:#E5432D;opacity:.45"></div>
<div class="blob" style="width:1100px;height:800px;left:0;top:1450px;background:#5A1A06;opacity:.8"></div>
<div class="safe">${who}
  <h1 style="position:absolute;top:140px;left:0;right:0;font-size:124px">Steal my list.</h1>
  <p class="sub" style="position:absolute;top:290px;left:40px;right:40px">My 26 favourite spots in 5 cities, ranked.</p>
  <div class="list glass">${rowHtml}</div>
  <div class="lock glass">+ 23 more when you add me</div>
  ${cta('Get my list on Chili', 'Free on the App Store')}
</div><div class="grain"></div></body></html>`;

(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  for (const [name, html] of [['a-your-type', typeCard], ['b-taste-match', taste], ['c-steal-my-list', list]]) {
    const fp = path.join(D, 'out', name + '.html'); require('fs').writeFileSync(fp, html);
    await p.goto('file://' + fp, { waitUntil: 'load' });
    await p.evaluate(() => document.fonts.ready);
    await p.waitForTimeout(250);
    await p.screenshot({ path: path.join(D, 'out', name + '.png') });
  }
  await b.close();
})();
