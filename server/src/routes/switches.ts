import crypto from "node:crypto";
import { Router, type Request, type Response } from "express";
import jwt from "jsonwebtoken";
import { z } from "zod";
import { env, hasEmail } from "../env.js";
import { prisma } from "../prisma.js";
import { spentThisMonth } from "../lib/askChili.js";
import { sendOtpEmail } from "../lib/email.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { change, COUNTRIES, forApps, inWords, lastChanges, switchesNow, type Seen } from "../lib/switches.js";
import { brandPage, esc } from "./pages.js";

/** What the apps ask as they open. Nobody has to be signed in, and a sign-in that no longer counts is never refused here. */
export const switchesApi = Router();
switchesApi.get("/switches", (_req, res) => {
  res.set("Cache-Control", "no-store").json({ switches: forApps() });
});

/**
 * /switches: every switch in plain words, for a phone. Only for ADMIN_EMAILS, who get in with a code sent to that address
 * and stay in for 30 days on that phone. The sign-in is good for this page alone: the apps' own routes don't take it.
 */
export const switchesPage = Router();
const COOKIE = "chili_switches", DAYS = 30, CODE_MS = 10 * 60_000;
const sends = slidingWindow(6, 60 * 60_000, "switches.sends"), sendsByIp = slidingWindow(10, 60 * 60_000, "switches.sendsByIp");
const tries = slidingWindow(30, 24 * 60 * 60_000, "switches.tries"), triesByIp = slidingWindow(15, 15 * 60_000, "switches.triesByIp");
/** One code at a time for each address, and five goes at it. In memory: after a restart you ask for another. */
const codes = new Map<string, { code: string; until: number; left: number }>();

const isEditor = (email: string) => env.adminEmails.includes(email);
const cookie = { httpOnly: true, secure: env.isProd, sameSite: "strict" as const, path: "/switches" };

/** Who's here, by name, or null. Somebody taken off ADMIN_EMAILS, banned, or signed out everywhere is out at once. */
async function editor(req: Request): Promise<string | null> {
  let email: string, iat: number;
  try {
    const t = jwt.verify(String(req.cookies?.[COOKIE] ?? ""), env.jwtSecret, { audience: "switches" }) as { email: string; iat: number };
    email = t.email; iat = t.iat;
  } catch { return null; }
  if (!isEditor(email)) return null;
  const u = await prisma.user.findFirst({ where: { email: { equals: email, mode: "insensitive" } }, select: { displayName: true, bannedAt: true, tokensValidAfter: true } });
  if (u?.bannedAt || (u?.tokensValidAfter && iat * 1000 < u.tokensValidAfter.getTime())) return null;
  return u?.displayName?.trim() || email;
}

const quiet = (res: Response) => res.set({ "Cache-Control": "no-store", "X-Robots-Tag": "noindex" });
const address = z.string().trim().toLowerCase().email().max(200);

switchesPage.post("/switches/code", async (req, res) => {
  quiet(res);
  const email = address.safeParse(req.body?.email);
  if (!email.success) return res.status(400).json({ error: "Write your email address." });
  if (!sendsByIp.take(req.ip || "unknown")) return res.status(429).json({ error: "Too many codes asked for. Try again in an hour." });
  // The answer is the same whoever asks, so this page never says who looks after Chili.
  if (isEditor(email.data) && sends.take(email.data)) {
    const code = String(crypto.randomInt(10_000_000, 100_000_000));
    codes.set(email.data, { code, until: Date.now() + CODE_MS, left: 5 });
    sendOtpEmail(email.data, code).then((r) => { if (!r.delivered && hasEmail) console.error("[switches] the code wasn't sent."); }).catch((e) => console.error("[switches]", (e as Error).message));
  }
  res.json({ sent: true });
});

switchesPage.post("/switches/enter", (req, res) => {
  quiet(res);
  const email = address.safeParse(req.body?.email), code = String(req.body?.code ?? "").replace(/\D/g, "");
  const no = () => res.status(400).json({ error: "That code isn't right, or it's too old. Ask for a new one if it keeps saying this." });
  if (!email.success || code.length !== 8) return no();
  if (!triesByIp.take(req.ip || "unknown")) return res.status(429).json({ error: "Too many tries. Wait 15 minutes." });
  const c = codes.get(email.data);
  if (!c || c.until < Date.now() || c.left < 1 || !isEditor(email.data) || !tries.take(email.data)) return no();
  c.left -= 1;
  if (!crypto.timingSafeEqual(Buffer.from(c.code), Buffer.from(code))) return no();
  codes.delete(email.data);
  res.cookie(COOKIE, jwt.sign({ email: email.data }, env.jwtSecret, { audience: "switches", expiresIn: `${DAYS}d` }), { ...cookie, maxAge: DAYS * 86_400_000 });
  res.json({ ok: true });
});

switchesPage.post("/switches/out", (_req, res) => {
  quiet(res).clearCookie(COOKIE, cookie).json({ ok: true });
});

switchesPage.post("/switches/set", async (req, res) => {
  quiet(res);
  const by = await editor(req);
  if (!by) return res.status(401).json({ error: "You've been signed out. Open the page again." });
  const b = z.object({ name: z.string().max(40), value: z.union([z.boolean(), z.number(), z.string().max(40), z.array(z.string().max(4)).max(200), z.null()]), seen: z.unknown() }).safeParse(req.body);
  if (!b.success) return res.status(400).json({ error: "That didn't come through. Try again." });
  const wrong = await change(b.data.name, b.data.value, b.data.seen, by);
  if (wrong) return res.status(409).json({ error: wrong });
  console.log(`[switches] ${b.data.name} changed to ${JSON.stringify(b.data.value)}`);
  res.json({ ok: true });
});

switchesPage.get("/switches", async (req, res) => {
  quiet(res);
  const who = await editor(req);
  const body = who ? page(switchesNow(), await lastChanges(), await spentThisMonth().catch(() => null), who) : enter();
  res.type("html").send(brandPage("Switches", STYLE + body, `<meta name="robots" content="noindex">`, { newIcon: true, quietFooter: true }));
});

const json = (v: unknown) => JSON.stringify(v).replace(/</g, "\\u003c");
const time = (d: Date) => `<time datetime="${d.toISOString()}">${d.toISOString().slice(0, 16).replace("T", " ")} UTC</time>`;

const STYLE = `<style>
  .icon{width:56px;height:56px;border-radius:14px;margin-bottom:24px}
  h1{font-size:34px} h2{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:24px;line-height:1.15;margin:44px 0 4px}
  .row{padding:20px 0;border-top:1px solid rgba(255,236,220,.12)} h2+.row{border-top:0}
  .head{display:flex;gap:16px;align-items:center;justify-content:space-between;min-height:44px}
  .row h3{font-size:17px;line-height:1.3;font-weight:600;margin:0;color:#F7EEE6}
  .row p{font-size:15px;line-height:1.45;margin:6px 0 0;color:rgba(247,238,230,.72)}
  .row p.who{color:rgba(247,238,230,.6)}
  button,select,input{font:inherit;color:inherit} button{cursor:pointer;border:0}
  :focus-visible{outline:2px solid #FF9A6E;outline-offset:3px}
  .sw{flex:none;display:flex;align-items:center;gap:10px;min-height:44px;padding:0;background:none;font-weight:600;font-size:15px}
  .sw i{width:52px;height:32px;border-radius:16px;background:rgba(247,238,230,.2);position:relative;transition:background .2s}
  .sw i::after{content:"";position:absolute;left:3px;top:3px;width:26px;height:26px;border-radius:13px;background:#F7EEE6;transition:transform .2s}
  .sw[aria-checked=true] i{background:#F0433A} .sw[aria-checked=true] i::after{transform:translateX(20px)}
  select,input{width:100%;min-height:50px;margin-top:12px;padding:0 14px;font-size:17px;border-radius:14px;border:1px solid rgba(247,238,230,.28);background:#1A1312}
  .chips{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}
  .chip{min-height:44px;padding:0 16px;border-radius:22px;background:rgba(255,255,255,.1);font-size:15px}
  .link{min-height:44px;padding:0;background:none;color:#FF9A6E;font-size:15px;text-align:left}
  .ask{margin-top:14px;padding:16px;border-radius:18px;background:rgba(255,255,255,.07);box-shadow:inset 0 0 0 1px rgba(255,255,255,.1)}
  .ask p{margin:0;color:#F7EEE6} .two{display:flex;gap:10px;margin-top:14px}
  .two button,.go{flex:1;min-height:50px;padding:0 14px;border-radius:25px;font-weight:600;font-size:16px;background:rgba(255,255,255,.12)}
  .two .yes,.go{background:#F7EEE6;color:#0B0807} .go{width:100%;margin-top:14px} button:disabled{opacity:.5}
  .bad{color:#FFB08A!important} .log{list-style:none;padding:0;margin:8px 0 0} .log li{padding:12px 0;border-top:1px solid rgba(255,236,220,.12);font-size:15px;line-height:1.45}
  .log li:first-child{border-top:0} .log span{display:block;color:rgba(247,238,230,.6)}
  label{font-size:15px;color:rgba(247,238,230,.72)}
  @media (prefers-reduced-motion:reduce){.sw i,.sw i::after{transition:none}}
</style>`;

/** Posts to this page and gives back what went wrong, or nothing. */
const POST = `function post(path,body){return fetch("/switches/"+path,{method:"POST",credentials:"same-origin",headers:{"Content-Type":"application/json"},body:JSON.stringify(body||{})})
  .then(function(r){return r.json().then(function(j){return r.ok?null:j.error||"That didn't work. Try again."})}).catch(function(){return "No connection. Nothing was changed, try again."})}`;

const enter = () => `<h1>Switches</h1>
<p>Turn parts of Chili on and off without an app update. Sign in with your editor's email address.</p>
<form id="mail"><label for="email">Email</label><input id="email" type="email" autocomplete="email" inputmode="email" autocapitalize="off" required>
<button class="go">Email me a code</button></form>
<form id="code" hidden><p>If that address looks after Chili, a code is on its way. It works for 10 minutes.</p><label for="digits">Code from the email</label>
<input id="digits" inputmode="numeric" autocomplete="one-time-code" maxlength="12" required><button class="go">Open switches</button>
<button class="link" type="button" id="again">Use another address, or send a new code</button></form>
<p class="bad" id="bad" role="alert"></p>
<script>(function(){${POST}
var mail=document.getElementById("mail"),code=document.getElementById("code"),email=document.getElementById("email"),digits=document.getElementById("digits"),bad=document.getElementById("bad");
function send(form,path,body,then){var b=form.querySelector(".go");b.disabled=true;bad.textContent="";post(path,body).then(function(e){b.disabled=false;if(e)bad.textContent=e;else then()})}
mail.addEventListener("submit",function(e){e.preventDefault();send(mail,"code",{email:email.value},function(){mail.hidden=true;code.hidden=false;digits.focus()})});
code.addEventListener("submit",function(e){e.preventDefault();send(code,"enter",{email:email.value,code:digits.value},function(){location.reload()})});
document.getElementById("again").addEventListener("click",function(){code.hidden=true;mail.hidden=false;digits.value="";bad.textContent=""});
})()</script>`;

const GROUPS: [string, string[]][] = [
  ["Features", ["booking", "chats", "chatsClosedIn", "pastPlaces", "trips", "pickForMe", "follows", "sitePhotos", "siteDishes"]],
  ["Pro and spending", ["proBanner", "proAskEvery", "askMonthlyUsd"]],
  ["App updates", ["forceStoreUpdate", "minAppVersion"]],
];

function row(x: Seen, spent: number | null): string {
  const { s, value, railway, changed } = x, id = `t-${s.name}`;
  const more = s.name === "askMonthlyUsd" && spent != null ? ` So far this month: US$${(spent / 1_000_000).toFixed(2)}.` : "";
  const controls = {
    onoff: "",
    choice: () => {
      const all = s.choices!.some((c) => c.value === value) ? s.choices! : [{ value: value as number, label: inWords(s, value) }, ...s.choices!];
      return `<select aria-labelledby="${id}">${all.map((c) => `<option value="${c.value}"${c.value === value ? " selected" : ""}>${esc(c.label)}</option>`).join("")}</select>`;
    },
    countries: () => {
      const on = value as string[];
      return `<div class="chips">${on.map((c) => `<button class="chip" type="button" data-off="${esc(c)}">${esc(COUNTRIES[c] ?? c)}: open again</button>`).join("") || "None"}</div>
<select aria-label="Close chats in another country"><option value="">Close chats in another country</option>${Object.entries(COUNTRIES).filter(([c]) => !on.includes(c)).sort((a, b) => a[1].localeCompare(b[1])).map(([c, n]) => `<option value="${c}">${esc(n)}</option>`).join("")}</select>`;
    },
    version: () => `<input aria-labelledby="${id}" inputmode="decimal" autocomplete="off" placeholder="Any version" value="${esc(value as string)}"><button class="link" type="button" data-save>Save this version</button>`,
  }[s.kind];
  return `<section class="row" data-name="${s.name}"><div class="head"><h3 id="${id}">${esc(s.title)}</h3>${s.kind === "onoff" ? `<button class="sw" type="button" role="switch" aria-checked="${value}" aria-labelledby="${id}"><span>${inWords(s, value)}</span><i></i></button>` : ""}</div>
<p>${esc(s.about + more)}</p>${typeof controls === "function" ? controls() : ""}
${changed ? `<p class="who">Changed by ${esc(changed.by)}, ${time(changed.at)}.</p><button class="link" type="button" data-back>Go back to the usual setting (${esc(inWords(s, railway))})</button>` : ""}
<div class="ask" hidden><p role="status"></p><div class="two"><button type="button" class="no">Cancel</button><button type="button" class="yes"></button></div></div></section>`;
}

function page(all: Seen[], log: Awaited<ReturnType<typeof lastChanges>>, spent: number | null, who: string): string {
  const by = new Map(all.map((x) => [x.s.name, x]));
  // What each change would do, worked out here, so the page and the rule can't say different things.
  const facts = Object.fromEntries(all.map((x) => {
    const asks: Record<string, string> = {};
    const add = (v: Seen["value"]) => { asks[JSON.stringify(v)] = x.s.asks(v); };
    if (x.s.kind === "onoff") { add(true); add(false); }
    if (x.s.kind === "choice") x.s.choices!.forEach((c) => add(c.value));
    if (x.s.kind === "countries") { const on = x.value as string[]; on.forEach((c) => add(on.filter((o) => o !== c))); Object.keys(COUNTRIES).filter((c) => !on.includes(c)).forEach((c) => add([...on, c])); }
    if (x.s.kind === "version") { add(""); asks.any = x.s.asks("{v}"); }
    add(x.railway);
    return [x.s.name, { value: x.value, railway: x.railway, asks }];
  }));
  return `<h1>Switches</h1>
<p>A change counts at once on the server. Phones pick it up the next time they open Chili.</p>
${GROUPS.map(([title, names]) => `<h2>${title}</h2>${names.map((n) => row(by.get(n)!, spent)).join("")}`).join("")}
<h2>Changes</h2>${log.length ? `<ul class="log">${log.map((c) => `<li>${esc(c.title)}: ${esc(c.from)} to ${esc(c.to)}${c.back ? " (back to the usual setting)" : ""}<span>${esc(c.by)}, ${time(c.at)}</span></li>`).join("")}</ul>` : `<p>Nothing has been changed here yet.</p>`}
<p style="margin-top:32px">Signed in as ${esc(who)}.</p><button class="link" type="button" id="out">Sign out</button>
<script>(function(){${POST}
var facts=${json(facts)};
document.querySelectorAll("time").forEach(function(t){t.textContent=new Date(t.dateTime).toLocaleString([],{day:"numeric",month:"short",hour:"numeric",minute:"2-digit"})});
document.querySelectorAll(".row").forEach(function(row){
  var name=row.dataset.name,f=facts[name],ask=row.querySelector(".ask"),says=ask.querySelector("p"),yes=ask.querySelector(".yes"),no=ask.querySelector(".no"),sel=row.querySelector("select"),inp=row.querySelector("input"),want,from;
  function put(v,label,el,back){var k=JSON.stringify(v);if(k===JSON.stringify(f.value)&&!back){close();return}
    want=back?null:v;from=el;says.className="";says.textContent=f.asks[k]||f.asks.any.replace("{v}",v);yes.textContent=label;yes.hidden=false;ask.hidden=false;yes.focus({preventScroll:true});ask.scrollIntoView({block:"nearest"})}
  function close(){ask.hidden=true;if(sel)sel.value=Array.isArray(f.value)?"":String(f.value);if(inp)inp.value=f.value;if(from)from.focus({preventScroll:true})}
  var sw=row.querySelector(".sw");if(sw)sw.addEventListener("click",function(){put(!f.value,f.value?"Turn off":"Turn on",sw)});
  if(sel)sel.addEventListener("change",function(){if(Array.isArray(f.value)){if(sel.value)put(f.value.concat(sel.value),"Close chats there",sel)}else put(Number(sel.value),"Change it",sel)});
  row.querySelectorAll("[data-off]").forEach(function(c){c.addEventListener("click",function(){put(f.value.filter(function(x){return x!==c.dataset.off}),"Open chats there",c)})});
  var save=row.querySelector("[data-save]");if(save)save.addEventListener("click",function(){put(inp.value.trim(),"Save",inp)});
  var back=row.querySelector("[data-back]");if(back)back.addEventListener("click",function(){put(f.railway,"Go back",back,true)});
  no.addEventListener("click",close);
  yes.addEventListener("click",function(){yes.disabled=no.disabled=true;post("set",{name:name,value:want,seen:f.value}).then(function(e){
    if(!e){location.reload();return}yes.disabled=no.disabled=false;says.textContent=e;says.className="bad"})});
});
document.getElementById("out").addEventListener("click",function(){post("out").then(function(){location.reload()})});
})()</script>`;
}
