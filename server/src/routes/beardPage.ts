import { Router, type Response } from "express";
import { BEARD_GOAL, beardDay, beardPeople, beardPhotoPath, beardPhotos, beardPicture, beardShare, say } from "../lib/beard.js";
import { APP_STORE_ID, brandPage, storeLink } from "./pages.js";

/**
 * /beard: the founder isn't shaving until 50,000 people use the app (the videos' words; counted as people who logged a place). The page shows the real count, which day it is,
 * the weekly photo, and a way to get the app. Hidden since 1 Jan 2027 (Boss dropped the idea); BEARD_PAGE=1 in Railway would show it again. /beard-preview is the
 * same page, always on and never indexed, so it can be looked at first.
 */
export const beardPageRouter = Router();
const json = (v: unknown) => JSON.stringify(v).replace(/</g, "\\u003c");
const origin = (host: string | undefined) => `https://${host ?? ""}`;

const STYLE = `<style>
  .icon{width:56px;height:56px;border-radius:14px;margin-bottom:30px}
  h1{font-size:34px;line-height:1.08;text-wrap:balance}
  .n{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:76px;line-height:1;letter-spacing:-1px;margin:30px 0 0;font-variant-numeric:tabular-nums}
  .of{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:22px;line-height:1.2;margin:6px 0 0}
  .bar{height:12px;border-radius:6px;margin:20px 0 10px;background:rgba(247,238,230,.14);overflow:hidden}
  .bar i{display:block;height:100%;min-width:6px;border-radius:6px;background:linear-gradient(90deg,#FF8A5C,#F0433A);transition:width .6s ease}
  .small{font-size:15px;color:rgba(247,238,230,.6);margin:0}
  .what{margin:30px 0 0}
  button.btn{width:100%;border:0;font-family:inherit;cursor:pointer}
  figure{margin:34px 0 0} figure img{display:block;width:100%;height:auto;border-radius:20px;background:rgba(255,255,255,.06)}
  figcaption{margin-top:8px;font-size:15px;color:rgba(247,238,230,.6)}
  .note{text-align:center;min-height:1.5em;margin:12px 0 0;font-size:15px}
  @media (prefers-reduced-motion:reduce){.bar i{transition:none}}
</style>`;

function page(base: string, day: number, people: number, android: boolean, ct: string) {
  const photos = beardPhotos();
  const get = android
    ? `<p class="what">Chili is on iPhone for now.</p>`
    : `<a class="btn ember" href="${storeLink(ct)}">Get Chili, it's free</a>`;
  return `${STYLE}
<p class="kick" id="day">Day ${day}</p>
<h1>I'm not shaving until 50,000 people use our app.</h1>
<p>Aditya, co-founder of Chili</p>
<p class="n" id="n">${say(people)}</p>
<p class="of">of ${say(BEARD_GOAL)} people have logged a place</p>
<div class="bar" role="img" aria-label="${say(people)} of ${say(BEARD_GOAL)} people"><i id="bar" style="width:${(beardShare(people) * 100).toFixed(2)}%"></i></div>
<p class="small">The real number, updated by itself. It counts everyone who has logged at least one restaurant, café or bar on Chili.</p>
<p class="what">Chili is an app that keeps your favourite restaurants, cafés and bars in one place, so you can find them again and share them with friends.</p>
${get}
<button class="btn glass" type="button" id="send">Send this to a friend</button>
<p class="note" id="note" role="status"></p>
${photos.map((p) => `<figure><img src="${base}/photo/${p.file}" alt="Aditya in week ${p.week}" loading="lazy"><figcaption>Week ${p.week}</figcaption></figure>`).join("\n")}
<script>
(function(){var base=${json(base)},goal=${BEARD_GOAL},n=document.getElementById("n"),bar=document.getElementById("bar"),day=document.getElementById("day"),note=document.getElementById("note");
function load(){fetch(base+"/count",{cache:"no-store"}).then(function(r){return r.json()}).then(function(j){
  if(typeof j.people!=="number")return;n.textContent=j.people.toLocaleString("en-US");bar.style.width=Math.min(100,j.people/goal*100).toFixed(2)+"%";day.textContent="Day "+j.day}).catch(function(){})}
setInterval(function(){if(!document.hidden)load()},30000);document.addEventListener("visibilitychange",function(){if(!document.hidden)load()});
document.getElementById("send").addEventListener("click",function(){var url=location.origin+base,text="He isn't shaving until 50,000 people use his app.";
  if(navigator.share){navigator.share({text:text,url:url}).catch(function(){});return}
  var done=function(){note.textContent="Link copied."};
  if(navigator.clipboard)navigator.clipboard.writeText(text+" "+url).then(done,function(){note.textContent=url});else note.textContent=url});
})()
</script>`;
}

function mount(base: string, on: () => boolean, indexed: boolean) {
  const gate = (res: Response) => (on() ? true : (res.status(404).end(), false));

  beardPageRouter.get(base, async (req, res) => {
    if (!gate(res)) return;
    const day = beardDay(), people = await beardPeople(), o = origin(req.get("host"));
    const android = /android/i.test(req.get("user-agent") ?? "");
    const desc = `Day ${day}. ${say(people)} of ${say(BEARD_GOAL)} people have logged a place on Chili so far.`;
    res.set("Cache-Control", "no-store").type("html").send(brandPage("Not shaving until 50,000 people use our app", page(base, day, people, android, "beard"), `
<meta name="description" content="${desc}">
<meta property="og:site_name" content="Chili"><meta property="og:title" content="I'm not shaving until 50,000 people use our app">
<meta property="og:description" content="${desc}">
<meta property="og:image" content="${o}${base}/card/${day}-${people}.png"><meta property="og:image:width" content="800"><meta property="og:image:height" content="420">
<meta property="og:type" content="website"><meta property="og:url" content="${o}${base}"><meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">${indexed ? "" : `<meta name="robots" content="noindex">`}`, { newIcon: true, quietFooter: true }));
  });

  beardPageRouter.get(`${base}/count`, async (_req, res) => {
    if (!gate(res)) return;
    res.set("Cache-Control", "no-store").json({ day: beardDay(), people: await beardPeople(), goal: BEARD_GOAL });
  });

  /** The picture for a chat. The day and count are in its name so a chat that kept an old one asks for the new one. */
  beardPageRouter.get(`${base}/card/:file`, async (_req, res) => {
    if (!gate(res)) return;
    res.set("Cache-Control", "public, max-age=600").type("png").send(beardPicture(beardDay(), await beardPeople()));
  });

  beardPageRouter.get(`${base}/photo/:file`, (req, res) => {
    if (!gate(res)) return;
    const file = beardPhotoPath(String(req.params.file));
    if (!file) return res.status(404).end();
    res.set("Cache-Control", "public, max-age=86400").sendFile(file, (e) => { if (e && !res.headersSent) res.status(404).end(); });
  });
}

mount("/beard", () => process.env.BEARD_PAGE === "1", true);
mount("/beard-preview", () => true, false);
