import { Router, type Request, type Response } from "express";
import { APP_STORE_ID, APP_STORE_URL, brandPage, esc } from "./pages.js";
import { TYPES } from "../lib/archetype.js";
import { CARD_2 } from "../lib/cardColours2.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { countWebType, typeFromThree, typePreview, validPicks, webTypeKeys, WEB_KINDS, WEB_TYPE_STEPS, WEB_WHYS, type WebTypeStep } from "../lib/webType.js";

/**
 * "What's your eating type?" for people who don't have Chili: name three places you love, tap what keeps you going
 * back to each, and get a type with its card, to keep in Chili or send to a friend. Nothing to install.
 *
 * /type is off until TYPE_PAGE=1 is set in Railway. /type-preview is the same page, always on, never indexed and
 * never counted, so it can be tried first.
 */
export const typePageRouter = Router();

const live = () => process.env.TYPE_PAGE === "1";
const tries = slidingWindow(120, 3_600_000, "typePage.tries");
const rgb = (x: readonly number[]) => `rgb(${x.join(",")})`;
const origin = (req: Request) => `${req.protocol === "http" && req.get("x-forwarded-proto") !== "https" ? "http" : "https"}://${req.get("host")}`;
const json = (x: unknown) => JSON.stringify(x).replace(/</g, "\\u003c");

const STYLE = `<style>
  .icon{width:56px;height:56px;border-radius:14px;margin-bottom:30px}
  [hidden]{display:none!important}
  .view{animation:in .45s cubic-bezier(.2,.8,.2,1) both}
  @keyframes in{from{opacity:0;transform:translateY(12px)}to{opacity:1;transform:none}}
  .step{float:right;margin-top:-64px;font-size:15px;font-weight:600;color:rgba(247,238,230,.6);font-variant-numeric:tabular-nums}
  label.f{display:block;margin-top:10px;padding:11px 18px 13px;border-radius:18px;background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  label.f:focus-within{background:rgba(255,255,255,.10);box-shadow:inset 0 0 0 1px rgba(255,255,255,.22)}
  label.f span{display:block;font-size:15px;font-weight:600;color:rgba(247,238,230,.6)}
  label.f input{display:block;width:100%;padding:0;border:0;outline:0;background:none;color:#F7EEE6;font:600 19px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
  label.f input::placeholder{color:rgba(247,238,230,.38);font-weight:400}
  label.name{margin-top:24px}
  button{font-family:inherit;cursor:pointer;-webkit-tap-highlight-color:transparent}
  button.btn{width:100%;border:0} button.btn:disabled{opacity:.4;cursor:default}
  .kinds{display:flex;gap:8px;margin-top:24px}
  .kinds button{flex:1;min-width:0;height:46px;border:0;border-radius:16px;font-size:16px;font-weight:600;color:#F7EEE6;background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  .kinds button[aria-pressed=true]{color:#0B0807;background:#F7EEE6}
  .ask{margin:26px 0 0;font-weight:600;color:#F7EEE6}
  .whys{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-top:12px}
  .whys button{min-height:58px;padding:8px 14px;border:0;border-radius:18px;text-align:left;font-size:16px;line-height:1.25;font-weight:600;color:#F7EEE6;text-wrap:balance;
    background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  .whys button.on{color:#0B0807;background:#F7EEE6}
  .whys button:active,.kinds button:active{transform:scale(.98)}
  button:focus-visible,a:focus-visible{outline:3px solid #FFB08A;outline-offset:2px}
  .link{display:block;margin:22px 0 0;padding:6px 0;border:0;background:none;font-size:16px;font-weight:600;color:rgba(247,238,230,.6)}
  .oops{color:#FFB08A;min-height:1.5em;margin:12px 0 0}
  .card{position:relative;width:100%;max-width:330px;margin:0 auto 28px;aspect-ratio:358/448;border-radius:24px;overflow:hidden;background-size:cover;background-position:center;
    box-shadow:0 24px 50px rgba(0,0,0,.6),inset 0 0 0 1px rgba(255,255,255,.10);animation:rise .9s cubic-bezier(.16,.84,.24,1) both}
  @keyframes rise{from{opacity:0;transform:translateY(26px) scale(.965)}to{opacity:1;transform:none}}
  .card b{position:absolute;left:20px;right:20px;bottom:46px;font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:30px;line-height:1.04;letter-spacing:-.2px}
  .card span{position:absolute;left:20px;right:20px;bottom:20px;font-size:15px;line-height:20px;font-weight:600;overflow-wrap:anywhere}
  .card i{position:absolute;left:20px;top:20px;font-style:normal;font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:22px;line-height:1}
  .card u{position:absolute;right:20px;top:22px;text-decoration:none;font-size:15px;font-weight:600}
  h2.line{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:26px;line-height:1.14;margin:0 0 10px;color:#F7EEE6;text-wrap:balance}
  .places{overflow-wrap:anywhere}
  .note{text-align:center;min-height:1.5em;margin:12px 0 0;font-size:15px}
  @media (prefers-reduced-motion:reduce){.view,.card{animation:none}}
</style>`;

function card(key: string, name = "", spots = "") {
  const c = CARD_2[key];
  return `<div class="card" style="background-color:${rgb(c.bg)};background-image:url(/brand/cards2/${key}-poster@2x.png);color:${rgb(c.fg)}">
<i>Chili</i><u id="spots">${esc(spots)}</u><b>${esc(TYPES[key].title)}</b><span id="who" style="color:${rgb(c.label)}">${esc(name)}</span></div>`;
}

/** The three places, then one question for each. The names stay in the browser. */
function askPage(base: string, counted: boolean) {
  return `${STYLE}
<div id="v0" class="view">
<h1>Name three places you <span class="hot">love</span></h1>
<p>A restaurant, a café, a bar. Anywhere in the world. Chili will tell you what they say about you.</p>
<form id="names" autocomplete="off">
${["The one you take everyone to", "The one you go to alone", "The one you still think about"].map((hint, i) =>
    `<label class="f"><span>${["First", "Second", "Third"][i]}</span><input id="p${i}" maxlength="60" placeholder="${hint}" enterkeyhint="${i < 2 ? "next" : "done"}"></label>`).join("\n")}
<label class="f name"><span>Your name</span><input id="me" maxlength="40" placeholder="For the card" autocomplete="given-name"></label>
<button class="btn ember" type="submit" disabled>Show me my type</button>
</form>
</div>
<div id="v1" class="view" hidden>
<div class="step" id="step"></div>
<h1>What keeps you going back to <span class="hot" id="place"></span>?</h1>
<div class="kinds" role="group" aria-label="What kind of place it is">${WEB_KINDS.map((k) => `<button type="button" value="${k.key}" aria-pressed="false">${esc(k.label)}</button>`).join("")}</div>
<p class="ask">Pick the truest one.</p>
<div class="whys">${WEB_WHYS.map((w) => `<button type="button" value="${w.key}">${esc(w.label)}</button>`).join("")}</div>
<p class="oops" role="alert"></p>
<button class="link" type="button" id="back">Back</button>
</div>
<script>
(function(){var base=${json(base)},counted=${json(counted)},picks=[{kind:"restaurant"},{kind:"restaurant"},{kind:"restaurant"}],at=0;
var $=function(i){return document.getElementById(i)},v0=$("v0"),v1=$("v1"),form=$("names"),go=form.querySelector("[type=submit]"),oops=v1.querySelector(".oops");
var ins=[0,1,2].map(function(i){return $("p"+i)}),kinds=v1.querySelectorAll(".kinds button"),whys=v1.querySelectorAll(".whys button");
function count(step){if(counted)try{fetch(base+"/step",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({step:step}),keepalive:true}).catch(function(){})}catch(e){}}
function ready(){go.disabled=!ins.every(function(x){return x.value.trim()})}
ins.forEach(function(x){x.addEventListener("input",ready)});ready();count("open");
function show(i){at=i;v0.hidden=i>=0;v1.hidden=i<0;if(i<0){window.scrollTo(0,0);return}
  v1.classList.remove("view");void v1.offsetWidth;v1.classList.add("view");oops.textContent="";
  $("step").textContent=(i+1)+" of 3";$("place").textContent=ins[i].value.trim();
  kinds.forEach(function(b){b.setAttribute("aria-pressed",String(b.value===picks[i].kind))});
  whys.forEach(function(b){b.classList.toggle("on",b.value===picks[i].why);b.disabled=false});window.scrollTo(0,0)}
form.addEventListener("submit",function(e){e.preventDefault();if(!go.disabled)show(0)});
$("back").addEventListener("click",function(){show(at-1)});
kinds.forEach(function(b){b.addEventListener("click",function(){picks[at].kind=b.value;kinds.forEach(function(k){k.setAttribute("aria-pressed",String(k===b))})})});
whys.forEach(function(b){b.addEventListener("click",function(){picks[at].why=b.value;whys.forEach(function(w){w.classList.toggle("on",w===b)});
  if(at<2){setTimeout(function(){show(at+1)},240);return}
  whys.forEach(function(w){w.disabled=true});
  fetch(base+"/read",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({picks:picks})})
  .then(function(r){return r.json().then(function(j){if(!r.ok)throw new Error(j.error);return j})})
  .then(function(j){try{sessionStorage.setItem("chiliType",JSON.stringify({key:j.key,name:$("me").value.trim(),places:ins.map(function(x){return x.value.trim()})}))}catch(e){}
    location.href=base+"/"+j.key+"#mine"})
  .catch(function(x){whys.forEach(function(w){w.disabled=false});oops.textContent=x instanceof TypeError||!x.message?"That didn't go through. Tap it again.":x.message})})});
})()
</script>`;
}

/**
 * A type's page. As the server sends it, it is what a friend sees from a shared link. In the browser of the person
 * who just answered (their places are in sessionStorage, and the link ends in #mine) it becomes their own.
 */
function typeHtml(key: string, base: string, android: boolean, counted: boolean) {
  const t = TYPES[key];
  const store = android
    ? `<p class="keepit">Chili is on iPhone for now.</p>`
    : `<a class="btn ember" id="get" href="${APP_STORE_URL}">Keep it on Chili</a>`;
  return `${STYLE}
<div class="view">
${card(key)}
<p class="kick" id="kick">A friend's eating type</p>
<h2 class="line">${esc(t.line)}</h2>
<div id="friend">
<p>Chili reads it from the restaurants, cafés and bars someone loves. Name three of yours and see what you are.</p>
<a class="btn ember" href="${base}">Find mine</a>
</div>
<div id="mine" hidden>
<p class="places" id="places"></p>
<p>That's a first read, from three places. Chili works out the real one from where you actually go, and it changes as you do.</p>
${store}
<button class="btn glass" type="button" id="send">Ask a friend what theirs is</button>
<p class="note" id="note" role="status"></p>
<a class="link" href="${base}" style="text-align:center;text-decoration:none">Start again</a>
</div>
</div>
<script>
(function(){var base=${json(base)},key=${json(key)},title=${json(t.title)},counted=${json(counted)},s=null,$=function(i){return document.getElementById(i)};
function count(step){if(counted)try{fetch(base+"/step",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({step:step}),keepalive:true}).catch(function(){})}catch(e){}}
try{s=JSON.parse(sessionStorage.getItem("chiliType")||"null")}catch(e){}
if(location.hash!=="#mine"||!s||s.key!==key){count("friend");return}
// The link they send must open as a friend's, not as theirs.
try{history.replaceState(null,"",location.pathname)}catch(e){}
$("friend").hidden=true;$("mine").hidden=false;$("kick").textContent="Your eating type";
$("who").textContent=s.name||"";$("spots").textContent="3 spots";
$("places").textContent=(s.places||[]).filter(Boolean).join(", ")+".";
var get=$("get");if(get)get.addEventListener("click",function(){count("store")});
var url=location.origin+base+"/"+key,text="I'm "+title+" on Chili. Name three places you love and see what you are.";
$("send").addEventListener("click",function(){count("share");
  if(navigator.share){navigator.share({title:"What's your eating type?",text:text,url:url}).catch(function(){});return}
  var done=function(){$("note").textContent="Copied. Paste it to a friend."};
  if(navigator.clipboard)navigator.clipboard.writeText(text+" "+url).then(done,function(){$("note").textContent=url});else $("note").textContent=url});
})()
</script>`;
}

function mount(base: string, on: () => boolean, counted: boolean) {
  const gate = (res: Response) => {
    if (on()) return true;
    res.status(404).end();
    return false;
  };
  const robots = counted ? "" : `<meta name="robots" content="noindex">`;

  typePageRouter.get(base, (req, res) => {
    if (!gate(res)) return;
    const url = `${origin(req)}${base}`;
    res.set("Cache-Control", "no-store").type("html").send(brandPage("What's your eating type?", askPage(base, counted), `
<meta name="description" content="Name three places you love. Chili tells you what they say about you.">
<meta property="og:site_name" content="Chili"><meta property="og:title" content="What's your eating type?">
<meta property="og:description" content="Name three places you love. Chili tells you what they say about you.">
<meta property="og:image" content="${origin(req)}/og/invite.jpg"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:type" content="website"><meta property="og:url" content="${url}"><meta name="twitter:card" content="summary_large_image">${robots}`));
  });

  /** Works out the type from the three kinds and reasons. The places' names are not sent. */
  typePageRouter.post(`${base}/read`, (req, res) => {
    if (!gate(res)) return;
    res.set("Cache-Control", "no-store");
    if (!tries.take(req.ip || "unknown")) return res.status(429).json({ error: "That's a lot of goes. Try again in an hour." });
    const picks = validPicks(req.body?.picks);
    if (!picks) return res.status(400).json({ error: "Pick one for each place first." });
    res.json({ key: typeFromThree(picks) });
    if (counted) void countWebType("done").catch(() => undefined);
  });

  typePageRouter.post(`${base}/step`, (req, res) => {
    if (!gate(res)) return;
    res.set("Cache-Control", "no-store").status(204).end();
    const step = req.body?.step as WebTypeStep;
    // "done" is counted where the type is worked out, so a page can't add to it.
    if (!counted || step === "done" || !WEB_TYPE_STEPS.includes(step) || !tries.take(req.ip || "unknown")) return;
    void countWebType(step).catch(() => undefined);
  });

  typePageRouter.get(`${base}/card/:file`, (req, res) => {
    if (!gate(res)) return;
    const png = typePreview(String(req.params.file).replace(/\.png$/, ""));
    if (!png) return res.status(404).end();
    res.set("Cache-Control", "public, max-age=604800").type("png").send(png);
  });

  typePageRouter.get(`${base}/:key`, (req, res) => {
    if (!gate(res)) return;
    const key = String(req.params.key);
    if (!webTypeKeys.includes(key)) return res.redirect(302, base);
    const t = TYPES[key];
    const o = origin(req);
    const android = /android/i.test(req.get("user-agent") ?? "");
    res.set("Cache-Control", "no-store").type("html").send(brandPage(t.title, typeHtml(key, base, android, counted), `
<meta name="description" content="${esc(t.line)} Name three places you love and see what you are.">
<meta property="og:site_name" content="Chili"><meta property="og:title" content="${esc(t.title)}. What's your eating type?">
<meta property="og:description" content="${esc(t.line)} Name three places you love and see what you are.">
<meta property="og:image" content="${o}${base}/card/${key}.png"><meta property="og:image:width" content="800"><meta property="og:image:height" content="420">
<meta property="og:type" content="website"><meta property="og:url" content="${o}${base}/${key}"><meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">${robots}`));
  });
}

mount("/type", live, true);
mount("/type-preview", () => true, false);
