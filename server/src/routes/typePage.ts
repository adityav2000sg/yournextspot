import { Router, type Request, type Response } from "express";
import { APP_STORE_ID, brandPage, esc, storeLink } from "./pages.js";
import { TYPES } from "../lib/archetype.js";
import { CARD_2 } from "../lib/cardColours2.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { findPlaces, nearFrom, placeKind, webSearchOn } from "../lib/webPlaces.js";
import { askPreview, countWebType, typeFromThree, typePreview, validPicks, webLine, webTypeKeys, WEB_KINDS, WEB_TYPE_STEPS, WEB_WHYS, type WebTypeStep } from "../lib/webType.js";

/**
 * "What's your eating type?" for people who don't have Chili: find three places you love (searched as you type,
 * like the app), tap what keeps you going back to each, and get a type with its card, to keep in Chili, save as a
 * picture or send to a friend. Nothing to install.
 *
 * /type is off until TYPE_PAGE=1 is set in Railway and place search has a key. /type-preview is the same page,
 * always on, never indexed and never counted, so it can be tried first.
 */
export const typePageRouter = Router();

const live = () => process.env.TYPE_PAGE === "1" && webSearchOn();
const tries = slidingWindow(120, 3_600_000, "typePage.tries");
const searches = slidingWindow(600, 3_600_000, "typePage.searches");
const rgb = (x: readonly number[]) => `rgb(${x.join(",")})`;
const origin = (req: Request) => `${req.protocol === "http" && req.get("x-forwarded-proto") !== "https" ? "http" : "https"}://${req.get("host")}`;
const json = (x: unknown) => JSON.stringify(x).replace(/</g, "\\u003c");

const STYLE = `<style>
  .icon{width:56px;height:56px;border-radius:14px;margin-bottom:30px}
  [hidden]{display:none!important}
  .view{animation:in .45s cubic-bezier(.2,.8,.2,1) both}
  @keyframes in{from{opacity:0;transform:translateY(12px)}to{opacity:1;transform:none}}
  .step{float:right;margin-top:-64px;font-size:15px;font-weight:600;color:rgba(247,238,230,.6);font-variant-numeric:tabular-nums}
  .f{position:relative;margin-top:10px;padding:11px 18px 13px;border-radius:18px;background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  .f:focus-within{background:rgba(255,255,255,.10);box-shadow:inset 0 0 0 1px rgba(255,255,255,.22)}
  .f.picked{box-shadow:inset 0 0 0 1px rgba(255,255,255,.22)}
  .f label{display:block;font-size:15px;font-weight:600;color:rgba(247,238,230,.6)}
  .f input{display:block;width:100%;padding:0;border:0;outline:0;background:none;color:#F7EEE6;font:600 19px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
  .f input::placeholder{color:rgba(247,238,230,.38);font-weight:400}
  .f .where{margin:2px 0 0;font-size:15px;line-height:1.35;color:rgba(247,238,230,.6);overflow-wrap:anywhere}
  .sug{list-style:none;margin:10px -8px -3px;padding:6px 0 0;border-top:1px solid rgba(255,236,220,.10)}
  .sug button{display:block;width:100%;padding:9px 8px;border:0;border-radius:12px;background:none;text-align:left;color:#F7EEE6;font-size:17px;line-height:1.3;font-weight:600;overflow-wrap:anywhere}
  .sug button span{display:block;font-size:15px;font-weight:400;color:rgba(247,238,230,.6)}
  .sug button:active,.sug button.at{background:rgba(255,255,255,.10)}
  .sug .quiet{padding:8px;font-size:14px;color:rgba(247,238,230,.5)}
  .f.name{margin-top:24px}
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
  .card u{position:absolute;right:20px;top:22px;max-width:60%;text-align:right;text-decoration:none;font-size:15px;line-height:1.25;font-weight:600;overflow-wrap:anywhere}
  h2.line{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:26px;line-height:1.14;margin:0 0 10px;color:#F7EEE6;text-wrap:balance}
  .places{overflow-wrap:anywhere}
  .note{text-align:center;min-height:1.5em;margin:12px 0 0;font-size:15px}
  @media (prefers-reduced-motion:reduce){.view,.card{animation:none}}
</style>`;

function card(key: string) {
  const c = CARD_2[key];
  return `<div class="card" style="background-color:${rgb(c.bg)};background-image:url(/brand/cards2/${key}-poster@2x.png);color:${rgb(c.fg)}">
<i>Chili</i><u id="cities"></u><b>${esc(TYPES[key].title)}</b><span id="who" style="color:${rgb(c.label)}"></span></div>`;
}

/** The three places, found as they type, then one question for each. */
function askPage(base: string, counted: boolean) {
  return `${STYLE}
<div id="v0" class="view">
<h1>Name three places you <span class="hot">love</span></h1>
<p>Search for three restaurants, cafés or bars you love, anywhere in the world. Chili will tell you your eating type.</p>
<form id="names" autocomplete="off">
${["Search for a place", "Search for a place", "Search for a place"].map((hint, i) =>
    `<div class="f" id="f${i}"><label for="p${i}">${["First place", "Second place", "Third place"][i]}</label><input id="p${i}" maxlength="80" placeholder="${hint}" enterkeyhint="search" autocapitalize="words" autocorrect="off" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="s${i}" aria-autocomplete="list">
<p class="where" id="w${i}" hidden></p><ul class="sug" id="s${i}" role="listbox" hidden></ul></div>`).join("\n")}
<div class="f name"><label for="me">Your name</label><input id="me" maxlength="40" placeholder="Shown on your card" autocomplete="given-name" enterkeyhint="done"></div>
<button class="btn ember" type="submit" disabled>See my eating type</button>
</form>
</div>
<div id="v1" class="view" hidden>
<div class="step" id="step"></div>
<h1>What keeps you going back to <span class="hot" id="place"></span>?</h1>
<div class="kinds" role="group" aria-label="What kind of place it is">${WEB_KINDS.map((k) => `<button type="button" value="${k.key}" aria-pressed="false">${esc(k.label)}</button>`).join("")}</div>
<p class="ask">Pick one.</p>
<div class="whys">${WEB_WHYS.map((w) => `<button type="button" value="${w.key}">${esc(w.label)}</button>`).join("")}</div>
<p class="oops" role="alert"></p>
<button class="link" type="button" id="back">Back</button>
</div>
<script>
(function(){var base=${json(base)},counted=${json(counted)},places=[null,null,null],picks=[{},{},{}],at=0,tz="";
try{tz=Intl.DateTimeFormat().resolvedOptions().timeZone||""}catch(e){}
var $=function(i){return document.getElementById(i)},v0=$("v0"),v1=$("v1"),form=$("names"),go=form.querySelector("[type=submit]"),oops=v1.querySelector(".oops");
var ins=[0,1,2].map(function(i){return $("p"+i)}),kinds=v1.querySelectorAll(".kinds button"),whys=v1.querySelectorAll(".whys button");
function el(tag,cls,text){var e=document.createElement(tag);if(cls)e.className=cls;if(text!=null)e.textContent=text;return e}
function count(step){if(counted)try{fetch(base+"/step",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({step:step}),keepalive:true}).catch(function(){})}catch(e){}}
function ready(){go.disabled=!places.every(Boolean)}
function near(){for(var i=2;i>=0;i--)if(places[i]&&places[i].lat!=null)return places[i].lat+","+places[i].lng;return ""}
count("open");

// One search box: suggestions under the field as they type, and a field only counts once a place is picked.
ins.forEach(function(input,i){var list=$("s"+i),where=$("w"+i),field=$("f"+i),timer=0,seq=0,rows=[],on=-1;
  function close(){list.hidden=true;list.textContent="";rows=[];on=-1;input.setAttribute("aria-expanded","false")}
  function mark(){rows.forEach(function(r,n){r.classList.toggle("at",n===on)})}
  function pick(p){places[i]=p;picks[i]={};input.value=p.name;where.textContent=p.where||"";where.hidden=!p.where;field.classList.add("picked");close();ready();
    if(p.ref&&!p.kind)fetch(base+"/kind?ref="+encodeURIComponent(p.ref)).then(function(r){return r.json()}).then(function(j){if(j.kind&&places[i]===p)p.kind=j.kind}).catch(function(){});
    var next=i<2&&!places[i+1]?ins[i+1]:places.every(Boolean)?$("me"):null;if(next)next.focus();else input.blur()}
  function show(q,found){close();
    found.places.forEach(function(p){var b=el("button",null,p.name);b.type="button";b.setAttribute("role","option");if(p.where)b.appendChild(el("span",null,p.where));
      b.addEventListener("click",function(){pick(p)});rows.push(b);var li=el("li");li.appendChild(b);list.appendChild(li)});
    // Never a dead end: a place the map doesn't have can still be named.
    var own=el("button",null,found.places.length?"None of these":"Use \\u201c"+q+"\\u201d");own.type="button";own.setAttribute("role","option");
    own.appendChild(el("span",null,found.places.length?"Use \\u201c"+q+"\\u201d as I typed it":found.by?"The map doesn't have it under that name. Adding the city can help.":"Search isn't answering right now."));
    own.addEventListener("click",function(){pick({name:q,where:"",city:"",country:""})});rows.push(own);var last=el("li");last.appendChild(own);list.appendChild(last);
    if(found.by==="google")list.appendChild(el("li","quiet","Powered by Google"));
    list.hidden=false;input.setAttribute("aria-expanded","true")}
  input.addEventListener("input",function(){places[i]=null;where.hidden=true;field.classList.remove("picked");ready();clearTimeout(timer);
    var q=input.value.trim();if(q.length<2){close();return}
    timer=setTimeout(function(){var mine=++seq;
      fetch(base+"/find?q="+encodeURIComponent(q)+"&near="+encodeURIComponent(near())+"&tz="+encodeURIComponent(tz))
      .then(function(r){return r.ok?r.json():{places:[],by:null}}).catch(function(){return{places:[],by:null}})
      .then(function(found){if(mine===seq&&input.value.trim()===q&&!places[i])show(q,found)})},220)});
  input.addEventListener("keydown",function(e){
    if(e.key==="ArrowDown"||e.key==="ArrowUp"){if(!rows.length)return;e.preventDefault();on=(on+(e.key==="ArrowDown"?1:-1)+rows.length)%rows.length;mark()}
    else if(e.key==="Enter"&&!places[i]){e.preventDefault();if(rows.length)rows[on<0?0:on].click()}
    else if(e.key==="Escape")close()});
  // Tapping a suggestion must not take the focus (and the list) away before the tap lands.
  list.addEventListener("pointerdown",function(e){e.preventDefault()});
  input.addEventListener("blur",function(){setTimeout(close,120)});
});

function show(i){at=i;v0.hidden=i>=0;v1.hidden=i<0;if(i<0){window.scrollTo(0,0);return}
  v1.classList.remove("view");void v1.offsetWidth;v1.classList.add("view");oops.textContent="";
  if(!picks[i].kind)picks[i].kind=places[i].kind||"restaurant";
  $("step").textContent=(i+1)+" of 3";$("place").textContent=places[i].name;
  kinds.forEach(function(b){b.setAttribute("aria-pressed",String(b.value===picks[i].kind))});
  whys.forEach(function(b){b.classList.toggle("on",b.value===picks[i].why);b.disabled=false});window.scrollTo(0,0)}
form.addEventListener("submit",function(e){e.preventDefault();if(!go.disabled)show(0)});
$("back").addEventListener("click",function(){show(at-1)});
kinds.forEach(function(b){b.addEventListener("click",function(){picks[at].kind=b.value;kinds.forEach(function(k){k.setAttribute("aria-pressed",String(k===b))})})});
whys.forEach(function(b){b.addEventListener("click",function(){picks[at].why=b.value;whys.forEach(function(w){w.classList.toggle("on",w===b)});
  if(at<2){var from=at;setTimeout(function(){if(at===from)show(from+1)},240);return}
  whys.forEach(function(w){w.disabled=true});
  var sent=picks.map(function(p,n){return{kind:p.kind,why:p.why,country:places[n].country||""}}),cities=[];
  places.forEach(function(p){if(p.city&&cities.indexOf(p.city)<0)cities.push(p.city)});
  fetch(base+"/read",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({picks:sent})})
  .then(function(r){return r.json().then(function(j){if(!r.ok)throw new Error(j.error);return j})})
  .then(function(j){try{sessionStorage.setItem("chiliType",JSON.stringify({key:j.key,name:$("me").value.trim(),places:places.map(function(p){return p.name}),cities:cities}))}catch(e){}
    location.href=base+"/"+j.key})
  .catch(function(x){whys.forEach(function(w){w.disabled=false});oops.textContent=x instanceof TypeError||!x.message?"That didn't go through. Tap it again.":x.message})})});
})()
</script>`;
}

/**
 * A type's page. As the server sends it, it is what a friend sees from a shared link. In the browser of the person
 * who just answered (their places are in sessionStorage) it becomes their own, and stays theirs on a reload.
 */
function typeHtml(key: string, base: string, android: boolean, counted: boolean) {
  const t = TYPES[key], c = CARD_2[key];
  const store = android
    ? `<p>Chili is on iPhone for now.</p>`
    : `<a class="btn ember" id="get" href="${storeLink("type")}">Get Chili, it's free</a>`;
  return `${STYLE}
<div class="view">
${card(key)}
<p class="kick" id="kick">A friend's eating type</p>
<h2 class="line" id="line">${esc(webLine(key, true))}</h2>
<div id="friend">
<p>Chili works out your eating type from the restaurants, cafés and bars you love. Search for three of yours to see it.</p>
<a class="btn ember" href="${base}">See my eating type</a>
</div>
<div id="mine" hidden>
<p class="places" id="places"></p>
<p>This is from three places. In the app, Chili works out your eating type from everywhere you go, and keeps all your places in one list.</p>
${store}
<button class="btn glass" type="button" id="save">Save as a picture</button>
<button class="btn glass" type="button" id="send">Send to a friend</button>
<p class="note" id="note" role="status"></p>
<a class="link" href="${base}" style="text-align:center;text-decoration:none">Start again</a>
</div>
</div>
<script>
(function(){var base=${json(base)},key=${json(key)},title=${json(t.title)},line=${json(webLine(key))},counted=${json(counted)},col=${json({ bg: rgb(c.bg), fg: rgb(c.fg), label: rgb(c.label) })};
var s=null,$=function(i){return document.getElementById(i)},note=$("note");
function count(step){if(counted)try{fetch(base+"/step",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({step:step}),keepalive:true}).catch(function(){})}catch(e){}}
try{s=JSON.parse(sessionStorage.getItem("chiliType")||"null")}catch(e){}
if(!s||s.key!==key){count("friend");return}
var cities=(s.cities||[]).filter(Boolean),where=cities.length>2?cities.length+" cities":cities.join(" \\u00b7 ");
$("friend").hidden=true;$("mine").hidden=false;$("kick").textContent="Your eating type";$("line").textContent=line;
$("who").textContent=s.name||"";$("cities").textContent=where;
$("places").textContent=(s.places||[]).filter(Boolean).join(", ")+".";
var get=$("get");if(get)get.addEventListener("click",function(){count("store")});
var url=location.origin+base+"/"+key,text="My eating type is "+title+". Find yours here.";
$("send").addEventListener("click",function(){count("share");
  if(navigator.share){navigator.share({title:"What's your eating type?",text:text,url:url}).catch(function(){});return}
  var done=function(){note.textContent="Copied. Paste it to a friend."};
  if(navigator.clipboard)navigator.clipboard.writeText(text+" "+url).then(done,function(){note.textContent=url});else note.textContent=url});

// The card as a picture, drawn here so the name and places never leave the phone. Sized for a story (1080 x 1920).
function wrap(x,str,max){var words=str.split(" "),lines=[],cur="";words.forEach(function(w){var t=cur?cur+" "+w:w;if(cur&&x.measureText(t).width>max){lines.push(cur);cur=w}else cur=t});if(cur)lines.push(cur);return lines}
function draw(img){var W=1080,H=1920,cv=document.createElement("canvas");cv.width=W;cv.height=H;var x=cv.getContext("2d");
  x.fillStyle=col.bg;x.fillRect(0,0,W,H);
  // Instagram covers about the top 250 and the bottom 340 of a story, so everything sits between them.
  var cw=760,ch=Math.round(cw*448/358),cx=160,cy=270,r=56;
  x.save();x.beginPath();x.moveTo(cx+r,cy);x.arcTo(cx+cw,cy,cx+cw,cy+ch,r);x.arcTo(cx+cw,cy+ch,cx,cy+ch,r);x.arcTo(cx,cy+ch,cx,cy,r);x.arcTo(cx,cy,cx+cw,cy,r);x.closePath();
  x.shadowColor="rgba(0,0,0,.45)";x.shadowBlur=70;x.shadowOffsetY=30;x.fillStyle=col.bg;x.fill();x.shadowColor="transparent";x.clip();x.drawImage(img,cx,cy,cw,ch);x.restore();
  x.textBaseline="alphabetic";x.fillStyle=col.fg;x.font="600 50px Bric, sans-serif";x.fillText("Chili",cx+48,cy+88);
  if(where){x.font="600 32px -apple-system, 'Segoe UI', sans-serif";x.textAlign="right";x.fillText(where,cx+cw-48,cy+84,cw/2);x.textAlign="left"}
  x.font="600 70px Bric, sans-serif";x.fillText(title,cx+48,cy+ch-(s.name?112:58),cw-96);
  if(s.name){x.fillStyle=col.label;x.font="600 34px -apple-system, 'Segoe UI', sans-serif";x.fillText(s.name,cx+48,cy+ch-52,cw-96)}
  x.fillStyle=col.fg;x.font="600 46px Bric, sans-serif";var y=cy+ch+92;wrap(x,line,cw).slice(0,2).forEach(function(l){x.fillText(l,cx,y,cw);y+=56});
  var names=(s.places||[]).filter(Boolean);
  if(names.length){x.fillStyle=col.label;x.font="600 32px -apple-system, 'Segoe UI', sans-serif";y+=10;wrap(x,"My three: "+names.join(", "),cw).slice(0,2).forEach(function(l){x.fillText(l,cx,y,cw);y+=42})}
  x.fillStyle=col.fg;x.font="600 36px Bric, sans-serif";x.fillText("What's your eating type? Find out on Chili.",cx,1560,cw);
  return cv}
var inApp=/Instagram|FBAN|FBAV|TikTok|Snapchat|Line\\//i.test(navigator.userAgent);
function showHere(blob){var old=document.getElementById("pic");if(old)old.remove();var im=document.createElement("img");im.id="pic";im.alt="Your eating type card";
  im.style.cssText="display:block;width:100%;height:auto;border-radius:20px;margin-top:16px";im.src=URL.createObjectURL(blob);note.after(im);
  note.textContent="Press and hold the picture, then save it.";im.scrollIntoView({behavior:"smooth",block:"center"})}
$("save").addEventListener("click",function(){var b=this;b.disabled=true;note.textContent="";count("save");
  var img=new Image();img.onerror=function(){b.disabled=false;note.textContent="The card didn't load. Try again."};
  img.onload=function(){(document.fonts&&document.fonts.load?document.fonts.load("600 70px Bric"):Promise.resolve()).catch(function(){}).then(function(){
    draw(img).toBlob(function(blob){b.disabled=false;if(!blob){note.textContent="The picture didn't save. Try again.";return}
      var file=null;try{file=new File([blob],"my-eating-type.png",{type:"image/png"})}catch(e){}
      if(!inApp&&file&&navigator.canShare&&navigator.canShare({files:[file]})){navigator.share({files:[file]}).catch(function(e){if(!e||e.name!=="AbortError")showHere(blob)});return}
      // Apps like Instagram open links in their own browser, which can't download a file: show the picture to save by hand.
      if(inApp||/iPhone|iPad|iPod/.test(navigator.userAgent)){showHere(blob);return}
      var a=document.createElement("a");a.href=URL.createObjectURL(blob);a.download="my-eating-type.png";document.body.appendChild(a);a.click();a.remove();
      note.textContent="Saved to your downloads."},"image/png")})};
  img.src="/brand/cards2/"+key+"-poster@3x.png"});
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
    const o = origin(req);
    res.set("Cache-Control", "no-store").type("html").send(brandPage("What's your eating type?", askPage(base, counted), `
<meta name="description" content="Search for three places you love and Chili tells you your eating type.">
<meta property="og:site_name" content="Chili"><meta property="og:title" content="What's your eating type?">
<meta property="og:description" content="Search for three places you love and Chili tells you your eating type.">
<meta property="og:image" content="${o}${base}/card/ask.png"><meta property="og:image:width" content="800"><meta property="og:image:height" content="420">
<meta property="og:type" content="website"><meta property="og:url" content="${o}${base}"><meta name="twitter:card" content="summary_large_image">${robots}`, { newIcon: true }));
  });

  /** Places as they type. The words go to the map service and are not kept. */
  typePageRouter.get(`${base}/find`, async (req, res) => {
    if (!gate(res)) return;
    res.set("Cache-Control", "no-store");
    const q = typeof req.query.q === "string" ? req.query.q.trim().slice(0, 80) : "";
    if (q.length < 2 || !searches.take(req.ip || "unknown")) return res.json({ places: [], by: null });
    res.json(await findPlaces(q, nearFrom(req.query.near, req.query.tz)));
  });

  /** Restaurant, café or bar, for the one place they picked. */
  typePageRouter.get(`${base}/kind`, async (req, res) => {
    if (!gate(res)) return;
    res.set("Cache-Control", "no-store");
    const ref = typeof req.query.ref === "string" ? req.query.ref : "";
    if (!ref || !searches.take(req.ip || "unknown")) return res.json({ kind: null });
    res.json({ kind: await placeKind(ref) });
  });

  /** Works out the type from each place's kind, reason and country. The places' names are not sent here. */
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
    const name = String(req.params.file).replace(/\.png$/, "");
    const png = name === "ask" ? askPreview() : typePreview(name);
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
<meta name="description" content="Search for three places you love to see your eating type.">
<meta property="og:site_name" content="Chili"><meta property="og:title" content="${esc(t.title)}. What's your eating type?">
<meta property="og:description" content="Search for three places you love to see your eating type.">
<meta property="og:image" content="${o}${base}/card/${key}.png"><meta property="og:image:width" content="800"><meta property="og:image:height" content="420">
<meta property="og:type" content="website"><meta property="og:url" content="${o}${base}/${key}"><meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">${robots}`, { newIcon: true }));
  });
}

mount("/type", live, true);
mount("/type-preview", () => true, false);
