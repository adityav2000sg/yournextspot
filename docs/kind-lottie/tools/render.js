// node render.js anim.json out.mp4 [bg=#1b1412] [size=480] [still.png]
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path'), { execSync } = require('child_process');
(async () => {
  const [,, anim, out, bg = '#1b1412', size = '480', still] = process.argv;
  const S = +size;
  const tmp = fs.mkdtempSync('/tmp/lotr-');
  const lib = '/tmp/lot/node_modules/lottie-web/build/player/lottie.min.js';
  const data = fs.readFileSync(anim, 'utf8');
  fs.writeFileSync(path.join(tmp, 'a.json.js'), 'window.ANIM=' + data + ';');
  fs.writeFileSync(path.join(tmp, 'p.html'), `<!doctype html><html><body style="margin:0;background:${bg}"><div id=c style="width:${S}px;height:${S}px"></div><script src="file://${lib}"></script><script src="a.json.js"></script><script>
  window.A = lottie.loadAnimation({container:document.getElementById('c'),renderer:'svg',loop:false,autoplay:false,animationData:window.ANIM,rendererSettings:{preserveAspectRatio:'xMidYMid meet'}});
  </script></body></html>`);
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: S, height: S }, deviceScaleFactor: 1 });
  await p.goto('file://' + path.join(tmp, 'p.html'));
  await p.waitForFunction(() => window.A && window.A.isLoaded);
  const info = await p.evaluate(() => ({ fr: window.A.frameRate, tf: window.A.totalFrames }));
  const fps = 30, secs = Math.min(info.tf / info.fr, 12);
  const n = Math.round(secs * fps);
  for (let i = 0; i < n; i++) {
    const f = (i / fps) * info.fr;
    await p.evaluate(f => window.A.goToAndStop(f, true), f);
    await p.screenshot({ path: path.join(tmp, `f${String(i).padStart(4, '0')}.png`) });
  }
  if (still) { await p.evaluate(f => window.A.goToAndStop(f, true), info.tf * 0.4); await p.screenshot({ path: still }); }
  await b.close();
  execSync(`ffmpeg -y -loglevel error -framerate ${fps} -i ${tmp}/f%04d.png -c:v libx264 -pix_fmt yuv420p -crf 18 ${out}`);
  console.log(JSON.stringify({ out, frames: n, srcFps: info.fr, srcFrames: info.tf }));
})();
