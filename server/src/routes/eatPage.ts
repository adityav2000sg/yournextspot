import { Router, type Request } from "express";
import { env } from "../env.js";
import { citiesForZone, countEat, EAT_FROM, EAT_STEPS, eatCities, eatCity, eatFrom, type EatKind, type EatStep } from "../lib/eat.js";
import { cityKey } from "../lib/guide.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { APP_STORE_ID, brandPage, esc, storeLink } from "./pages.js";

/**
 * - /c, /f        printed on the coffee and food hoodies as a short address of our own, in capitals (HTTPS://<NAME>/C), so they
 *                 must answer for as long as those exist. Change where they go, never remove them. One letter keeps the code small.
 * - /w, /w/f      the same two pages under the longer addresses drawn first. Keep them too.
 * - /eat          Chili's pick for coffee (or food, with k=food) in the city, then Chili. The hoodie says "I've had", which is the
 *                 wearer's own answer, so this page always says the pick is ours
 * - /eat/places   the places for a city, or for a time zone. A zone with several cities answers with a choice instead
 */
export const eatPageRouter = Router();

const BOT = /bot|crawl|spider|preview|facebookexternalhit|whatsapp|telegram|slack|discord|twitter|linkedin|embed|curl|wget|headless/i;
const person = slidingWindow(1, 24 * 3_600_000), taps = slidingWindow(80, 3_600_000);
const isPerson = (req: Request) => { const ua = req.get("user-agent") ?? ""; return ua !== "" && !BOT.test(ua); };
const cityName = (s: string) => s.replace(/(^|\s)\p{L}/gu, (c) => c.toUpperCase()).replace(/ Dc$/, " DC");
const json = (v: unknown) => JSON.stringify(v).replace(/</g, "\\u003c");

function count(req: Request, from: ReturnType<typeof eatFrom>, step: EatStep) {
  const ip = req.ip || "unknown";
  if (!isPerson(req) || !taps.take(ip)) return;
  void countEat(from, step === "scan" && person.take(`${from}|${ip}`) ? ["scan", "people"] : [step]).catch(() => undefined);
}

eatPageRouter.get(["/c", "/w"], (_req, res) => res.set("Cache-Control", "no-store").redirect(302, "/eat?f=h"));
eatPageRouter.get(["/f", "/w/f"], (_req, res) => res.set("Cache-Control", "no-store").redirect(302, "/eat?f=h&k=food"));

const wanted = (v: unknown): EatKind => (v === "food" ? "food" : "coffee");
const cityJson = (key: string, want: EatKind) => ({ key, city: cityName(key), ...eatCity(key, want) });
eatPageRouter.get("/eat/places", (req, res) => {
  const asked = cityKey(String(req.query.city ?? "").slice(0, 60));
  const found = eatCities().includes(asked) ? [asked] : citiesForZone(String(req.query.zone ?? "").slice(0, 60));
  res.set("Cache-Control", "public, max-age=3600").json(found.length === 1 ? cityJson(found[0], wanted(req.query.k))
    : { key: null, city: null, places: [], choices: found.map((key) => ({ key, city: cityName(key) })) });
});

eatPageRouter.post("/eat/step", (req, res) => {
  res.status(204).end();
  const step = req.body?.step as EatStep;
  if (EAT_STEPS.includes(step) && step !== "scan" && step !== "people" && step !== "store") count(req, eatFrom(req.body?.from), step);
});

eatPageRouter.get("/eat/get", (req, res) => {
  const from = eatFrom(req.query.f);
  count(req, from, "store");
  res.set("Cache-Control", "no-store").redirect(302, storeLink(from === "w" ? "eat" : from === "s" ? "eat-shared" : EAT_FROM.h));
});

eatPageRouter.get("/eat", (req, res) => {
  const from = eatFrom(req.query.f), android = /android/i.test(req.get("user-agent") ?? "");
  count(req, from, "scan");
  // A link somebody sent opens on the place they picked, if it's really one of ours.
  const asked = cityKey(String(req.query.c ?? "").slice(0, 60)), city = eatCities().includes(asked) ? asked : null;
  const want = wanted(req.query.k), places = city ? eatCity(city, want).places : [], named = String(req.query.p ?? "").slice(0, 160);
  const at = Math.max(0, places.findIndex((p) => p.name === named)), sent = places[at]?.name === named ? places[at] : null;
  const desc = sent && city ? `${esc(sent.name)}, ${esc(cityName(city))}. Picked by Chili.` : `Chili's pick for ${want} in your city.`;
  const start = city ? { ...cityJson(city, want), at } : null;
  const title = `Chili's pick for ${city ? eatCity(city, want).kind : want}`;
  const meta = `<meta name="robots" content="noindex"><meta name="description" content="${desc}"><meta property="og:site_name" content="Chili"><meta property="og:title" content="${title}"><meta property="og:description" content="${desc}">
<meta property="og:image" content="${env.publicWebBase}/og/invite.jpg"><meta name="twitter:card" content="summary_large_image">${android ? "" : `<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`}
<style>
main{padding-top:24px;min-height:100svh;display:flex;flex-direction:column}main>.icon{width:52px;height:52px;border-radius:13px;margin-bottom:16px}footer{margin-top:auto;padding-top:36px}
.ask{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:22px;letter-spacing:-.02em;color:#F7EEE6;margin:0}
.in{position:relative;display:inline-flex;align-items:center;gap:7px;min-height:44px;color:#FF9A6E;font-weight:600;margin:0 0 18px;align-self:flex-start}
.in select{position:absolute;inset:0;width:100%;height:100%;opacity:0;font-size:17px;cursor:pointer}.in:focus-within{outline:2px solid #FF9A6E;outline-offset:3px;border-radius:8px}
#name{font-size:clamp(46px,15vw,76px);line-height:.98;letter-spacing:-.035em;margin:0 0 12px;overflow-wrap:break-word;text-wrap:balance}#name.long{font-size:clamp(36px,11vw,54px)}
#line{min-height:3em;margin:0}#which{margin-top:4px}#which .btn{margin-top:10px}.pair{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}.pair .btn{margin-top:12px;padding-inline:6px;font-size:16px}
button.btn{border:0;font-family:inherit;width:100%;cursor:pointer}.btn:focus-visible{outline:2px solid #FF9A6E;outline-offset:3px}
.get{margin-top:24px;padding:22px;border-radius:26px;background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}.get p{text-wrap:balance}.get p{margin:0}.get .btn{margin-top:18px}
@media(prefers-reduced-motion:no-preference){.in2{animation:up .32s cubic-bezier(.2,.8,.2,1)}@keyframes up{from{opacity:0;transform:translateY(14px)}}}
</style>`;
  const get = android
    ? `<div class="get"><p>This is from Chili, an app that keeps all your favourite restaurants, cafés and bars in one place. It's only on iPhone for now.</p></div>`
    : `<div class="get"><p>This is from Chili, an app that keeps all your favourite restaurants, cafés and bars in one place.</p><a class="btn ember" href="/eat/get?f=${from}">Get Chili, it's free</a></div>`;
  res.set("Cache-Control", "no-store").type("html").send(brandPage(title, `
<p class="ask" id="ask">${title}</p>
<label class="in"><span id="city">${start ? esc(start.city) : "Finding your city"}</span><svg width="12" height="8" viewBox="0 0 12 8" aria-hidden="true"><path d="M1 1.5 6 6.5 11 1.5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>
<select id="pick" aria-label="City"><option value="" disabled${start ? "" : " selected"}>Pick a city</option>${eatCities().map((c) => `<option value="${esc(c)}"${c === city ? " selected" : ""}>${esc(cityName(c))}</option>`).join("")}<option value="none">My city isn't here</option></select></label>
<div aria-live="polite"><h1 id="name">&nbsp;</h1><p id="line"></p></div>
<div id="which" hidden></div>
<div id="acts" hidden><div class="pair"><button class="btn glass" id="next">Another</button><a class="btn glass" id="map" target="_blank" rel="noopener">Directions</a><button class="btn glass" id="send">Share</button></div></div>
<noscript><p><a href="/best" style="color:#FF9A6E">Pick your city</a></p></noscript>
${get}
<script>(function(){
var from=${json(from)},kind=${json(want)},base=${json(env.publicWebBase)},d=${json(start)},i=d?d.at:0,$=function(x){return document.getElementById(x)};
function step(s){try{fetch("/eat/step",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({step:s,from:from}),keepalive:true}).catch(function(){})}catch(e){}}
function show(){var p=d.places[i],n=$("name");n.textContent=p.name;n.className="in2"+(p.name.length>16||/\\S{11,}/.test(p.name)?" long":"");$("line").textContent=p.line+".";$("line").className="";
 n.style.animation="none";void n.offsetWidth;n.style.animation="";
 $("map").href="https://maps.apple.com/?q="+encodeURIComponent(p.name+" "+d.city);${android ? `$("map").href="https://www.google.com/maps/search/?api=1&query="+encodeURIComponent(p.name+" "+d.city);` : ""}
 $("ask").textContent="Chili's pick for "+d.kind+" in "+d.city;$("city").textContent="Change city";$("pick").value=d.key;$("which").hidden=true;$("acts").hidden=false}
function ask(l){none("Which city are you in?");$("city").textContent="Another city";var w=$("which");w.textContent="";l.forEach(function(c){var b=document.createElement("button");b.className="btn glass";b.textContent=c.city;b.onclick=function(){load("city="+encodeURIComponent(c.key))};w.appendChild(b)});w.hidden=false}
function none(t){$("which").hidden=true;$("city").textContent="Pick a city";$("name").className="long";$("name").textContent=t;$("line").textContent="";$("acts").hidden=true}
function load(q){fetch("/eat/places?k="+kind+"&"+q).then(function(r){if(!r.ok)throw 0;return r.json()}).then(function(x){if(x.choices&&x.choices.length)return ask(x.choices);if(!x.places.length)return none("Which city are you in?");d=x;i=0;show()}).catch(function(){none("That didn't load. Pick your city to try again.")})}
$("next").onclick=function(){i=(i+1)%d.places.length;show();step("another")};
$("map").onclick=function(){step("maps")};
$("pick").onchange=function(){if(this.value==="none"){none("We don't have your city yet");$("line").textContent="Chili still works there. You can save the places you like and see where your friends go.";return}load("city="+encodeURIComponent(this.value))};
$("send").onclick=function(){var p=d.places[i],u=base+"/eat?f=s&k="+d.kind+"&c="+encodeURIComponent(d.key)+"&p="+encodeURIComponent(p.name),b=this;step("share");
 if(navigator.share)return navigator.share({text:p.name+" in "+d.city+", from Chili",url:u}).catch(function(){});
 if(navigator.clipboard)navigator.clipboard.writeText(u).then(function(){b.textContent="Link copied";setTimeout(function(){b.textContent="Share"},1800)}).catch(function(){})};
if(d)show();else{var z="";try{z=Intl.DateTimeFormat().resolvedOptions().timeZone||""}catch(e){}load("zone="+encodeURIComponent(z))}
})()</script>`, meta));
});
