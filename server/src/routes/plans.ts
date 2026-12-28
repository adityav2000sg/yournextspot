import crypto from "node:crypto";
import { Router, type Request, type Response } from "express";
import type { Prisma } from "@prisma/client";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { isPro } from "../lib/appStore.js";
import { inviteMisses } from "../lib/inviteLookup.js";
import { CHOICES, MAX_VOICES, PLAN_KINDS, tableOf, type PlanKind } from "../lib/plans.js";
import { pushToUser } from "../lib/push.js";
import { firstOf, pushText } from "../lib/pushText.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { blockedIds } from "../lib/social.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { DIETARY } from "./native.js";
import { APP_STORE_ID, APP_STORE_URL, brandPage, esc } from "./pages.js";

/**
 * Plans (Chili Pro). Whoever has Pro makes one: when, what, where. The phone works out three places with /recs/rank,
 * weighed for everyone going, and one link gets the answers and the votes. Answering and voting are always free, in
 * the app (plansRouter, under /native) or on the web without it (planPagesRouter, GET /plan/:token).
 *
 * What someone can't eat, would rather skip or wants to spend is shown to the plan's owner only; everyone with the
 * link sees names, places and votes. Nothing from Google is kept. A plan is deleted 30 days after its day.
 */
export const plansRouter = Router();
export const planPagesRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

const planTries = slidingWindow(40, 24 * 3_600_000, "plans.make");
const guestTries = slidingWindow(40, 3_600_000, "plans.guest");
const SHOW_MS = 2 * 86_400_000, KEEP_MS = 30 * 86_400_000;

const Cuisines = z.array(z.string().trim().min(1).max(40)).max(12).default([]);
const VoiceIn = z.object({ diet: z.array(z.enum(DIETARY)).max(7).default([]), up: Cuisines, skip: Cuisines, budget: z.number().int().min(0).max(4).default(0) });
const Fields = z.object({
  when: z.coerce.date(),
  tz: z.string().max(60).optional(),
  kind: z.enum(PLAN_KINDS),
  city: z.string().trim().max(100).default(""),
  area: z.string().trim().max(100).default(""),
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  radius: z.number().int().min(100).max(40_000).default(2000),
  budget: z.number().int().min(0).max(4).default(0),
});
const Pick = z.object({
  key: z.string().min(1).max(200),
  name: z.string().trim().min(1).max(200),
  kind: z.string().max(40).default(""),
  cuisine: z.string().max(60).default(""),
  area: z.string().max(100).default(""),
  city: z.string().max(100).default(""),
  country: z.string().max(60).default(""),
  lat: z.number(), lng: z.number(),
  why: z.string().max(200).default(""),
  vote: z.object({ kind: z.string().max(20), line: z.string().max(240), source: z.string().max(80).optional(), url: z.string().url().max(600).regex(/^https:\/\//).optional() }).optional(),
});
type Pick = z.infer<typeof Pick>;

const zone = (z: string | undefined) => {
  if (!z) return undefined;
  try { new Intl.DateTimeFormat("en", { timeZone: z }); return z; } catch { return undefined; }
};
const sha = (s: string) => crypto.createHash("sha256").update(s).digest("hex");
const TOKEN = /^[A-Za-z0-9_-]{16}$/;
const full = { voices: { orderBy: { createdAt: "asc" as const } }, owner: { select: { displayName: true } } };
type Full = Prisma.PlanGetPayload<{ include: { voices: true; owner: { select: { displayName: true } } } }>;
const picksOf = (p: { picks: Prisma.JsonValue }) => (Array.isArray(p.picks) ? p.picks : []) as unknown as Pick[];
const over = (p: { at: Date }) => Date.now() > p.at.getTime() + SHOW_MS;
export const planUrl = (token: string) => `${env.publicWebBase}/plan/${token}`;

/** The plan as one person sees it. Only its owner sees what the others said. */
function shape(p: Full, viewer: { userId?: string; voiceId?: string }) {
  const mine = !!viewer.userId && p.ownerId === viewer.userId;
  const isMe = (v: { id: string; userId: string | null }) => (viewer.userId ? v.userId === viewer.userId : v.id === viewer.voiceId);
  const late = p.voices.map((v) => v.answeredAt).filter((d): d is Date => !!d && !!p.picksAt && d > p.picksAt).sort((a, b) => a.getTime() - b.getTime())[0];
  return {
    id: p.id, token: p.token, url: planUrl(p.token), when: p.at, tz: p.timeZone, kind: p.kind, city: p.city, area: p.area,
    lat: p.lat, lng: p.lng, radius: p.radius, budget: p.budget, mine, owner: { name: p.owner.displayName ?? "Friend" },
    picks: picksOf(p).map((k) => ({ ...k, votes: p.voices.filter((v) => v.votes.includes(k.key)).map((v) => v.name) })),
    chosen: p.chosen,
    voices: p.voices.map((v) => ({
      id: v.id, name: v.name, me: isMe(v), userId: mine ? v.userId : null, answered: !!v.answeredAt, voted: v.votes.length > 0,
      ...(mine || isMe(v) ? { diet: v.diet, up: v.up, skip: v.skip, budget: v.budget } : {}),
    })),
    ...(mine ? { table: tableOf(p.voices, p.budget), staleSince: late ?? null } : {}),
  };
}

const load = (where: { id: string } | { token: string }) => prisma.plan.findUnique({ where, include: full });
const gone = (res: Response) => res.status(404).json({ error: "That plan isn't there any more." });

/** The plan, when this person made it or is in it. */
async function mineOrIn(id: string, userId: string): Promise<Full | null> {
  const p = await load({ id });
  return p && (p.ownerId === userId || p.voices.some((v) => v.userId === userId)) ? p : null;
}
async function owned(id: string, userId: string): Promise<Full | null> {
  const p = await load({ id });
  return p?.ownerId === userId ? p : null;
}

function tellOwner(p: Full, name: string, from?: string) {
  void pushToUser(p.ownerId, (l) => pushText.planAnswered(firstOf(name, l), l), { thread: `plan-${p.id}`, kind: "plan", collapseId: `plan-${p.id}`, data: { plan: p.id }, from });
}

plansRouter.get("/plans", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const plans = await prisma.plan.findMany({
    where: { at: { gte: new Date(Date.now() - SHOW_MS) }, OR: [{ ownerId: userId }, { voices: { some: { userId } } }] },
    include: full, orderBy: { at: "asc" }, take: 30,
  });
  res.set("Cache-Control", "private, no-store").json({ plans: plans.map((p) => shape(p, { userId })) });
});

plansRouter.post("/plans", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const f = Fields.extend({ voice: VoiceIn.optional() }).safeParse(req.body);
  if (!f.success || f.data.when.getTime() < Date.now() - 86_400_000 || f.data.when.getTime() > Date.now() + 400 * 86_400_000) return res.status(400).json({ error: "Check the day and the place." });
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { proUntil: true, displayName: true, dietary: true } });
  if (!user) return res.status(401).json({ error: "Sign in again." });
  if (!isPro(user)) return res.status(402).json({ error: "Making a plan is part of Chili Pro.", code: "pro" });
  if (!planTries.take(userId)) return res.status(429).json(TOO_MANY);
  await prisma.plan.deleteMany({ where: { at: { lt: new Date(Date.now() - KEEP_MS) } } });
  const { when, tz, voice, ...rest } = f.data;
  const mine = voice ?? { diet: user.dietary, up: [], skip: [], budget: 0 };
  const p = await prisma.plan.create({
    data: {
      ...rest, at: when, timeZone: zone(tz), token: crypto.randomBytes(12).toString("base64url"), ownerId: userId,
      voices: { create: { userId, name: user.displayName ?? "Friend", ...mine, answeredAt: new Date() } },
    },
    include: full,
  });
  res.json(shape(p, { userId }));
});

/** Opened from a link, signed in: you're in, free. With a `voice`, that's your answer (again, if you change it). */
plansRouter.post("/plans/join/:token", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const voice = VoiceIn.optional().safeParse(req.body?.voice);
  if (!voice.success) return res.status(400).json({ error: "Check your answer." });
  const p = TOKEN.test(req.params.token) ? await load({ token: req.params.token }) : null;
  if (!p || over(p) || (await blockedIds(userId)).has(p.ownerId)) return gone(res);
  const was = p.voices.find((v) => v.userId === userId);
  if (!was && p.voices.length >= MAX_VOICES) return res.status(400).json({ error: "That's a full table already." });
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { displayName: true, dietary: true } });
  const answer = voice.data ? { ...voice.data, answeredAt: new Date() } : {};
  await prisma.planVoice.upsert({
    where: { planId_userId: { planId: p.id, userId } },
    create: { planId: p.id, userId, name: user.displayName ?? "Friend", diet: user.dietary, ...answer },
    update: answer,
  });
  if (voice.data && !was?.answeredAt && p.ownerId !== userId) tellOwner(p, user.displayName ?? "", userId);
  res.json(shape((await load({ id: p.id }))!, { userId }));
});

plansRouter.get("/plans/:id", requireAuth, async (req, res) => {
  const p = await mineOrIn(req.params.id, me(req).userId);
  if (!p) return gone(res);
  res.set("Cache-Control", "private, no-store").json(shape(p, { userId: me(req).userId }));
});

plansRouter.patch("/plans/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Only what was sent: a missing radius or budget stays as it was, never back to the default.
  const sent = Object.keys((req.body ?? {}) as object);
  const f = Fields.partial().safeParse(req.body);
  if (!f.success) return res.status(400).json({ error: "Check the day and the place." });
  if (!(await owned(req.params.id, userId))) return gone(res);
  const { when, tz, ...rest } = Object.fromEntries(Object.entries(f.data).filter(([k]) => sent.includes(k))) as typeof f.data;
  await prisma.plan.update({ where: { id: req.params.id }, data: { ...rest, ...(when ? { at: when } : {}), ...(zone(tz) ? { timeZone: tz } : {}) } });
  res.json(shape((await load({ id: req.params.id }))!, { userId }));
});

plansRouter.delete("/plans/:id", requireAuth, async (req, res) => {
  await prisma.plan.deleteMany({ where: { id: req.params.id, ownerId: me(req).userId } });
  res.json({ ok: true });
});

/** The places on the table, from the owner's phone. Votes for a place that dropped out go with it. */
plansRouter.put("/plans/:id/picks", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ picks: z.array(Pick).min(1).max(5) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check the places." });
  const p = await owned(req.params.id, userId);
  if (!p) return gone(res);
  // A rating on Google Maps is Google's: the phone shows it live, and it's never kept here.
  const picks = body.data.picks.map((k) => (k.vote?.kind === "crowd" ? { ...k, vote: undefined } : k));
  const keys = new Set(picks.map((k) => k.key));
  await prisma.$transaction([
    prisma.plan.update({ where: { id: p.id }, data: { picks: JSON.parse(JSON.stringify(picks)), picksAt: new Date(), ...(p.chosen && !keys.has(p.chosen) ? { chosen: null } : {}) } }),
    ...p.voices.filter((v) => v.votes.some((k) => !keys.has(k))).map((v) => prisma.planVoice.update({ where: { id: v.id }, data: { votes: v.votes.filter((k) => keys.has(k)) } })),
  ]);
  res.json(shape((await load({ id: p.id }))!, { userId }));
});

plansRouter.post("/plans/:id/vote", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ keys: z.array(z.string().max(200)).max(5) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check your vote." });
  const p = await mineOrIn(req.params.id, userId);
  const v = p?.voices.find((x) => x.userId === userId);
  if (!p || !v) return gone(res);
  const keys = new Set(picksOf(p).map((k) => k.key));
  await prisma.planVoice.update({ where: { id: v.id }, data: { votes: [...new Set(body.data.keys)].filter((k) => keys.has(k)) } });
  res.json(shape((await load({ id: p.id }))!, { userId }));
});

plansRouter.post("/plans/:id/decide", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ key: z.string().max(200).nullable() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  const p = await owned(req.params.id, userId);
  if (!p) return gone(res);
  const pick = picksOf(p).find((k) => k.key === body.data.key);
  if (body.data.key && !pick) return res.status(400).json({ error: "That place isn't on the plan any more." });
  await prisma.plan.update({ where: { id: p.id }, data: { chosen: pick?.key ?? null } });
  if (pick && pick.key !== p.chosen) {
    for (const v of p.voices) {
      if (!v.userId || v.userId === userId) continue;
      void pushToUser(v.userId, (l) => pushText.planChosen(firstOf(p.owner.displayName, l), pick.name, l), { thread: `plan-${p.id}`, kind: "plan", collapseId: `plan-${p.id}`, data: { plan: p.id }, from: userId });
    }
  }
  res.json(shape((await load({ id: p.id }))!, { userId }));
});

// ---------- On the web, without the app ----------

const cookieName = (token: string) => `chili_plan_${token}`;
const DIET_NAMES: Record<(typeof DIETARY)[number], string> = {
  vegetarian: "Vegetarian", vegan: "Vegan", halal: "Halal", kosher: "Kosher", "no-pork": "No pork", "no-alcohol": "No alcohol", "gluten-free": "Gluten-free",
};

async function guestPlan(req: Request): Promise<{ p: Full; voice: Full["voices"][number] | undefined; hash: string | null } | null> {
  const token = req.params.token;
  const ip = req.ip || "unknown";
  if (!TOKEN.test(token) || !inviteMisses.allowed(ip)) return null;
  const p = await load({ token });
  if (!p) { inviteMisses.hit(ip); return null; }
  if (over(p)) return null;
  const key = (req.cookies as Record<string, unknown> | undefined)?.[cookieName(token)];
  const hash = typeof key === "string" && key ? sha(key) : null;
  return { p, voice: hash ? p.voices.find((v) => v.secretHash === hash) : undefined, hash };
}

function when(p: { at: Date; timeZone: string | null }) {
  const o = { timeZone: p.timeZone ?? "UTC" };
  return `${p.at.toLocaleDateString("en-GB", { ...o, weekday: "long", day: "numeric", month: "long" })}, ${p.at.toLocaleTimeString("en-GB", { ...o, hour: "2-digit", minute: "2-digit" })}`;
}

const PLAN_CSS = `<style>
main .icon{width:64px;height:64px;border-radius:15px;margin-bottom:20px} h1{text-wrap:balance}
details{margin:0 0 22px} summary{cursor:pointer;color:#FF9A6E;font-weight:600;padding:10px 0;list-style:none} summary::-webkit-details-marker{display:none} details[open]>summary{margin-bottom:12px}
fieldset{border:0;padding:0;margin:0 0 22px} legend{font-weight:600;color:#F7EEE6;padding:0;margin:0 0 10px}
.chips{display:flex;flex-wrap:wrap;gap:8px} .chips label{position:relative}
.chips input{position:absolute;opacity:0;inset:0;width:100%;height:100%;margin:0;cursor:pointer}
.chips span{display:block;padding:11px 15px;border-radius:14px;background:rgba(255,255,255,.07);box-shadow:inset 0 0 0 1px rgba(255,255,255,.1);color:#F7EEE6;font-size:16px}
.chips input:checked+span{background:#F7EEE6;color:#1E1A16;box-shadow:none} .chips input:focus-visible+span{outline:2px solid #FF9A6E;outline-offset:2px}
.name{width:100%;font:inherit;font-size:17px;color:#F7EEE6;background:rgba(255,255,255,.07);border:0;border-radius:14px;padding:15px 16px;box-shadow:inset 0 0 0 1px rgba(255,255,255,.12)}
button.btn{width:100%;border:0;font:inherit;font-weight:600;cursor:pointer} button.btn.ember{background:#A3172B;box-shadow:none} button[disabled]{opacity:.5}
.place{padding:18px;border-radius:20px;background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08);margin:0 0 12px}
.place.on{box-shadow:inset 0 0 0 2px #FF9A6E} .place h2{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:24px;line-height:1.12;margin:0 0 4px;overflow-wrap:anywhere}
.place p{margin:0 0 6px;font-size:15px} .place .vote{color:#F7EEE6} .place a{color:#FF9A6E;text-decoration:none;display:inline-block;padding:8px 0}
.place button{font:inherit;font-weight:600;width:100%;border:0;border-radius:14px;padding:13px;margin-top:8px;color:#F7EEE6;background:rgba(255,255,255,.1);cursor:pointer}
.place.on button{background:#F7EEE6;color:#1E1A16} .small{font-size:14px;color:rgba(247,238,230,.6)} .err{color:#FFB08A;min-height:1.5em;margin:10px 0 0}
</style>`;

function chips(name: string, all: [string, string][], on: string[], type = "checkbox") {
  return `<div class="chips">${all.map(([v, t]) => `<label><input type="${type}" name="${name}" value="${esc(v)}"${on.includes(v) ? " checked" : ""}><span>${esc(t)}</span></label>`).join("")}</div>`;
}

planPagesRouter.get("/plan/:token", async (req, res) => {
  res.set("Cache-Control", "private, no-store").type("html");
  const g = await guestPlan(req);
  const robots = `<meta name="robots" content="noindex">`;
  if (!g) {
    return res.status(404).send(brandPage("Chili", `<p class="kick">Chili</p><h1>This plan's over</h1>
<p>Or the link's missing a piece. Ask whoever sent it for a new one.</p><a class="btn ember" href="${APP_STORE_URL}">Get Chili on the App Store</a>`, robots));
  }
  const { p, voice } = g;
  const owner = esc((p.owner.displayName ?? "").trim().split(/\s+/)[0] || "A friend");
  const kind = (PLAN_KINDS as readonly string[]).includes(p.kind) ? (p.kind as PlanKind) : "restaurant";
  const what = { restaurant: "going out to eat", coffee: "going for coffee", bar: "going for drinks" }[kind];
  const where = esc([p.area, p.city].filter((x, i, a) => x && a.indexOf(x) === i).join(", "));
  const picks = picksOf(p), chosen = picks.find((k) => k.key === p.chosen);
  const title = `${owner}'s ${what}. You in?`;
  const meta = `${robots}<meta property="og:site_name" content="Chili"><meta property="og:title" content="${title}">
<meta property="og:description" content="${esc(when(p))}${where ? `, ${where}` : ""}. Say what you're up for and vote on the place. No app needed.">
<meta property="og:image" content="${env.publicWebBase}/og/invite.jpg"><meta property="og:type" content="website">
<meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=yournextspot://plan/${p.token}">${PLAN_CSS}`;
  const names = p.voices.map((v) => esc(v.name.trim().split(/\s+/)[0]));
  const head = `<p class="kick">${esc(when(p))}${where ? ` · ${where}` : ""}</p>
<h1>${chosen ? `It's ${esc(chosen.name)}` : voice ? "Which one?" : `${owner}'s ${what}`}</h1>`;

  const place = (k: Pick) => {
    const votes = p.voices.filter((v) => v.votes.includes(k.key)).map((v) => esc(v.name.trim().split(/\s+/)[0]));
    const on = !!voice?.votes.includes(k.key);
    const maps = `https://maps.apple.com/?q=${encodeURIComponent(k.name)}&ll=${k.lat},${k.lng}`;
    return `<div class="place${on || k.key === p.chosen ? " on" : ""}"><h2>${esc(k.name)}</h2>
<p>${[k.cuisine, k.area].filter(Boolean).map(esc).join(" · ")}</p>
${k.vote ? `<p class="vote">${k.vote.url ? `<a href="${esc(k.vote.url)}" rel="noopener nofollow" target="_blank">${esc(k.vote.line)}</a>` : esc(k.vote.line)}</p>` : ""}
${votes.length ? `<p>${votes.join(", ")} voted for this</p>` : ""}
<a href="${esc(maps)}" rel="noopener" target="_blank">See it on the map</a>
${chosen ? "" : `<button type="button" data-key="${esc(k.key)}" aria-pressed="${on}">${on ? "You're up for this" : "I'm up for this"}</button>`}</div>`;
  };

  const form = `<form id="f">
${voice ? "" : `<fieldset><legend><label for="n">Your first name</label></legend><input class="name" id="n" name="name" maxlength="40" autocomplete="given-name" required></fieldset>`}
<fieldset><legend>Anything you don't eat or drink?</legend>${chips("diet", DIETARY.map((d) => [d, DIET_NAMES[d]]), voice?.diet ?? [])}</fieldset>
<fieldset><legend>Up for</legend>${chips("up", CHOICES[kind].map((c) => [c, c]), voice?.up ?? [])}</fieldset>
<details${voice?.skip.length || voice?.budget ? " open" : ""}><summary>Something to skip, or a budget?</summary><fieldset><legend>Rather skip</legend>${chips("skip", CHOICES[kind].map((c) => [c, c]), voice?.skip ?? [])}</fieldset>
<fieldset><legend>Spend</legend>${chips("budget", [["0", "Anything"], ["1", "Low"], ["2", "Medium"], ["3", "High"], ["4", "Splash out"]], [String(voice?.budget ?? 0)], "radio")}</fieldset></details>
<button class="btn ember" type="submit">${voice ? "Save" : "I'm in"}</button>
<p class="err" id="e" role="alert"></p>
<p class="small">Only ${owner} sees what you don't eat, what you'd skip and what you'd spend. It's deleted a month after the day.</p></form>`;

  const get = `<a class="btn glass" href="${APP_STORE_URL}">Get Chili, it's free</a>`;
  const who = `<p>${names.length === 1 ? `Just ${names[0]} so far.` : `Going: ${names.join(", ")}.`}</p>`;
  const body = !voice ? `${head}<p>Say what you're up for, then vote on the place. No app needed.</p>${chosen ? place(chosen) : ""}${form}`
    : `${head}${who}${chosen ? place(chosen) : picks.length ? `<p>Tap every place you'd be happy with.</p>${picks.map(place).join("")}` : `<p>You're in. ${owner} is lining up the places. Come back to this link to vote.</p>`}
<p class="err" id="ve" role="alert"></p>${chosen ? "" : `<details><summary>Change your answer</summary>${form}</details>`}${get}`;
  const script = `<script>(function(){
var base=location.pathname.replace(/\\/$/,"");
function send(path,body,err){return fetch(base+path,{method:"POST",credentials:"same-origin",headers:{"content-type":"application/json"},body:JSON.stringify(body)})
.then(function(r){return r.json().catch(function(){return{}}).then(function(j){if(!r.ok)throw new Error(j.error||"That didn't go through. Try again.");return j})})
.catch(function(e){err.textContent=e instanceof TypeError?"No connection. Try again.":e.message;throw e})}
var f=document.getElementById("f"),e=document.getElementById("e");
if(f){f.addEventListener("change",function(ev){var t=ev.target;if(t.checked&&(t.name==="up"||t.name==="skip")){var o=t.name==="up"?"skip":"up";
f.querySelectorAll('input[name="'+o+'"]').forEach(function(x){if(x.value===t.value)x.checked=false})}});
f.addEventListener("submit",function(ev){ev.preventDefault();e.textContent="";var d=new FormData(f),b=f.querySelector("button[type=submit]");b.disabled=true;
send("/voice",{name:d.get("name")||undefined,diet:d.getAll("diet"),up:d.getAll("up"),skip:d.getAll("skip"),budget:Number(d.get("budget")||0)},e).then(function(){location.reload()},function(){b.disabled=false})})}
document.querySelectorAll("button[data-key]").forEach(function(b){b.addEventListener("click",function(){
var on=b.getAttribute("aria-pressed")!=="true";b.disabled=true;
var keys=[].filter.call(document.querySelectorAll("button[data-key]"),function(x){return x===b?on:x.getAttribute("aria-pressed")==="true"}).map(function(x){return x.dataset.key});
send("/vote",{keys:keys},document.getElementById("ve")).then(function(){location.reload()},function(){b.disabled=false})})})
})()</script>`;
  res.send(brandPage(title, body + script, meta));
});

planPagesRouter.post("/plan/:token/voice", async (req, res) => {
  const g = await guestPlan(req);
  if (!g) return gone(res);
  if (!guestTries.take(req.ip || "unknown")) return res.status(429).json(TOO_MANY);
  const v = VoiceIn.extend({ name: z.string().trim().min(1).max(40).optional() }).safeParse(req.body);
  if (!v.success) return res.status(400).json({ error: "Check your answer." });
  const { name, ...answer } = v.data;
  if (g.voice) {
    await prisma.planVoice.update({ where: { id: g.voice.id }, data: { ...answer, answeredAt: new Date() } });
    return res.json({ ok: true });
  }
  if (!name) return res.status(400).json({ error: "What's your first name?" });
  if (isObjectionable(name)) return res.status(400).json(BLOCKED);
  if (g.p.voices.length >= MAX_VOICES) return res.status(400).json({ error: "That's a full table already." });
  const key = crypto.randomBytes(24).toString("base64url");
  await prisma.planVoice.create({ data: { planId: g.p.id, secretHash: sha(key), name, ...answer, answeredAt: new Date() } });
  res.cookie(cookieName(g.p.token), key, { httpOnly: true, sameSite: "lax", secure: env.isProd, path: `/plan/${g.p.token}`, maxAge: 60 * 86_400_000 });
  tellOwner(g.p, name);
  res.json({ ok: true });
});

planPagesRouter.post("/plan/:token/vote", async (req, res) => {
  const g = await guestPlan(req);
  if (!g?.voice) return gone(res);
  const body = z.object({ keys: z.array(z.string().max(200)).max(5) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check your vote." });
  const keys = new Set(picksOf(g.p).map((k) => k.key));
  await prisma.planVoice.update({ where: { id: g.voice.id }, data: { votes: [...new Set(body.data.keys)].filter((k) => keys.has(k)) } });
  res.json({ ok: true });
});
