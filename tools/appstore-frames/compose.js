// node compose.js spec.json outdir  — spec: [{shot, title, sub, theme:'burgundy'|'cream'|'char', layout:'phone'|'hero', out}]
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [,, specPath, outDir] = process.argv;
const spec = JSON.parse(fs.readFileSync(specPath, 'utf8'));
const W = +(process.env.W || 1320), H = +(process.env.H || 2868);
const d64=(f,m)=>`data:${m};base64,`+fs.readFileSync(f).toString('base64');
const font = d64(path.resolve(__dirname,'../../native/YourNextSpot/Resources/Fonts/BricolageDisplay-SemiBold.ttf'),'font/ttf');
const logo = d64(path.resolve(__dirname,'../../native/YourNextSpot/Resources/Assets.xcassets/Logo.imageset/Logo.png'),'image/png');
const themes = {
  burgundy: { bg: 'radial-gradient(120% 80% at 50% 0%, #8E0F1E 0%, #5A0812 55%, #2B0409 100%)', ink: '#FFF5EA', sub: 'rgba(255,245,234,.72)', glow: 'rgba(255,120,90,.20)' },
  char:     { bg: 'radial-gradient(120% 80% at 50% 0%, #2A1A17 0%, #16100E 60%, #0C0807 100%)', ink: '#FFF5EA', sub: 'rgba(255,245,234,.62)', glow: 'rgba(163,23,43,.35)' },
  cream:    { bg: 'radial-gradient(120% 80% at 50% 0%, #FFF8F0 0%, #FBE9D8 100%)', ink: '#5A0812', sub: 'rgba(30,26,22,.62)', glow: 'rgba(163,23,43,.12)' },
};
function html(s) {
  const t = themes[s.theme || 'burgundy'];
  const shot = s.shot ? d64(path.resolve(s.shot),'image/png') : '';
  const pw = s.pw || 930, ph = Math.round(pw * 2868 / 1320), bez = 26, r = 150;
  return `<!doctype html><html><head><style>
  @font-face{font-family:Bric;src:url(${font})}
  *{margin:0;box-sizing:border-box}
  body{width:${W}px;height:${H}px;overflow:hidden;background:${t.bg};font-family:Bric;position:relative}
  .glow{position:absolute;left:50%;top:${H*0.62}px;width:1500px;height:1500px;transform:translate(-50%,-50%);background:radial-gradient(circle,${t.glow},transparent 60%)}
  .copy{position:absolute;left:110px;right:110px;top:170px;text-align:left}
  h1{color:${t.ink};font-size:${s.size||124}px;line-height:1.0;letter-spacing:-3px;font-weight:600}
  p{color:${t.sub};font-family:Inter, sans-serif;font-size:50px;line-height:1.3;margin-top:36px;font-weight:400;letter-spacing:-.3px}
  .phone{position:absolute;left:50%;top:${s.top||640}px;transform:translateX(-50%);width:${pw+bez*2}px;height:${ph+bez*2}px;border-radius:${r+bez}px;
    background:linear-gradient(145deg,#3a3634,#121010 40%,#2a2624);padding:${bez}px;
    box-shadow:0 0 0 3px rgba(255,255,255,.07), 0 60px 120px rgba(0,0,0,.45), 0 20px 40px rgba(0,0,0,.3)}
  .screen{width:${pw}px;height:${ph}px;border-radius:${r}px;overflow:hidden;position:relative;background:#000}
  .screen img{width:100%;height:100%;display:block}
  .island{position:absolute;top:${Math.round(pw*0.028)}px;left:50%;transform:translateX(-50%);width:${Math.round(pw*0.30)}px;height:${Math.round(pw*0.088)}px;background:#000;border-radius:999px}
  .hero{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center}
  .hero img{width:300px;height:300px;border-radius:68px;box-shadow:0 30px 80px rgba(0,0,0,.4)}
  .hero h1{font-size:200px;margin-top:70px}
  .hero p{font-size:58px}
  </style></head><body><div class="glow"></div>
  ${s.layout==='hero' ? `<div class="hero"><img src="${logo}"><h1>${s.title}</h1><p>${s.sub||''}</p></div>` : `
  <div class="copy"><h1>${s.title}</h1>${s.sub?`<p>${s.sub}</p>`:''}</div>
  <div class="phone"><div class="screen"><img src="${shot}"><div class="island"></div></div></div>`}
  </body></html>`;
}
(async () => {
  const b = await chromium.launch(); const pg = await b.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
  fs.mkdirSync(outDir, { recursive: true });
  for (const s of spec) {
    await pg.setContent(html(s), { waitUntil: 'load' }); await pg.evaluate(() => document.fonts.ready);
    await pg.screenshot({ path: path.join(outDir, s.out) });
  }
  await b.close();
})();
