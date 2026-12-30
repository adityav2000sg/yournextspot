import crypto from "node:crypto";
import { Router, type Request, type Response } from "express";
import { z } from "zod";
import { env, hasR2 } from "../env.js";
import { isPro } from "../lib/appStore.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { sgDay } from "../lib/growthDays.js";
import { cityKey } from "../lib/guide.js";
import { downloadUrl } from "../lib/r2.js";
import { TOO_MANY, slidingWindow } from "../lib/rateLimit.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { prisma } from "../prisma.js";
import { APP_STORE_ID, copyOnGet, esc } from "./pages.js";
import { storeLink } from "./pages.js";

/**
 * "Your guide" (Chili Pro): one city, in someone's name, as a link they send when a friend asks "where should I eat?".
 * - The web page shows the first five places and keeps Get Chili in view; the rest are in the app.
 * - Free: one city, five places, no photos. Pro: every city, every place, the photos they picked, and guide analytics.
 * - Only what the owner chose is ever stored here. Dates and companions are never part of it.
 * Pro is read when the page is opened, so a guide grows back by itself when someone returns to Pro.
 */
export const cityGuidesApi = Router();
export const cityGuidesPages = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

export const ON_WEB = 5;
export const FREE_PLACES = 5;

const place = z.object({
  key: z.string().trim().min(1).max(200),
  name: z.string().trim().min(1).max(160),
  kind: z.enum(["restaurant", "coffee", "bar"]),
  cuisine: z.string().trim().max(60).nullish(),
  area: z.string().trim().max(80).nullish(),
  lat: z.number().min(-90).max(90).nullish(),
  lng: z.number().min(-180).max(180).nullish(),
  verdict: z.number().int().min(3).max(5),
  /** What to order, how it feels and a line of their own: each only if they left it in. */
  order: z.string().trim().max(120).nullish(),
  vibe: z.string().trim().max(60).nullish(),
  note: z.string().trim().max(240).nullish(),
  price: z.number().int().min(1).max(4).nullish(),
  /** One of their own uploaded visit photos, chosen for this guide. */
  photoId: z.string().max(60).nullish(),
});
type GuidePlace = z.infer<typeof place>;
const body = z.object({
  city: z.string().trim().min(1).max(100),
  country: z.string().trim().regex(/^[A-Za-z]{2}$/).nullish(),
  intro: z.string().trim().max(240).nullish(),
  live: z.boolean().optional(),
  /** Pro isn't on sale in this person's country: no limits, and this guide stays whole once it is. */
  noShop: z.boolean().optional(),
  places: z.array(place).min(1).max(100),
});

const slugOf = (city: string) => cityKey(city).replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "") || "city";
const VERDICT: Record<number, string> = { 3: "Solid", 4: "Would go back", 5: "Obsessed" };
const firstName = (n: string | null | undefined) => (n ?? "").trim().split(/\s+/)[0] || "A friend";

type Row = { token: string; slug: string; city: string; country: string | null; live: boolean; intro: string | null; places: unknown; updatedAt: Date };
const urlOf = (g: { token: string; slug: string }, username: string | null) =>
  `${env.publicWebBase}${username ? `/@${username}/${encodeURIComponent(g.slug)}` : `/g/${g.token}`}`;

/** What this guide may show right now: everything on Pro, five places and no photos without it. */
export function visible(places: GuidePlace[], pro: boolean): GuidePlace[] {
  return pro ? places : places.slice(0, FREE_PLACES).map(({ photoId: _p, ...p }) => p);
}

const saves = slidingWindow(60, 3_600_000, "guides.save");

/** Your guides, newest first, each with its link and (on Pro) its last 30 days. */
cityGuidesApi.get("/my-guides", requireAuth, async (req, res) => {
  const user = await prisma.user.findUniqueOrThrow({ where: { id: me(req).userId }, select: { username: true, proUntil: true } });
  const pro = isPro(user);
  const rows = await prisma.cityGuide.findMany({
    where: { userId: me(req).userId }, orderBy: { updatedAt: "desc" },
    include: { days: { where: { day: { gte: sgDay(new Date(Date.now() - 29 * 86_400_000)) } }, orderBy: { day: "asc" } } },
  });
  const total = await prisma.cityGuideDay.groupBy({ by: ["guideId"], where: { guideId: { in: rows.map((r) => r.id) } }, _sum: { opens: true, gets: true, saves: true } });
  const sums = new Map(total.map((t) => [t.guideId, t._sum]));
  res.set("Cache-Control", "private, no-store").json({
    pro,
    guides: rows.map((g) => ({
      city: g.city, country: g.country, slug: g.slug, live: g.live, intro: g.intro, url: urlOf(g, user.username), updatedAt: g.updatedAt,
      places: g.places, shown: visible(g.places as GuidePlace[], pro || g.whole).length, whole: g.whole,
      // Everyone sees that it's being opened. Saves and the days are guide analytics.
      opens: sums.get(g.id)?.opens ?? 0,
      ...(pro || g.whole ? { gets: sums.get(g.id)?.gets ?? 0, saves: sums.get(g.id)?.saves ?? 0, days: g.days.map(({ guideId: _g, ...d }) => d) } : {}),
    })),
  });
});

/** Publish a city, or bring it up to date. Without Pro: the first city only. */
cityGuidesApi.put("/my-guides", requireAuth, async (req, res) => {
  const b = body.safeParse(req.body);
  if (!b.success) return res.status(400).json({ error: "Check the guide." });
  const userId = me(req).userId, d = b.data;
  if (!saves.take(userId)) return res.status(429).json(TOO_MANY);
  if ([d.intro, ...d.places.flatMap((p) => [p.order, p.vibe, p.note])].some((t) => t && isObjectionable(t))) return res.status(400).json(BLOCKED);
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { username: true, proUntil: true } });
  const slug = slugOf(d.city);
  const pro = isPro(user), whole = d.noShop === true || (await prisma.cityGuide.findUnique({ where: { userId_slug: { userId, slug } }, select: { whole: true } }))?.whole === true;
  if (!pro && !whole && (await prisma.cityGuide.count({ where: { userId, slug: { not: slug } } })) > 0) {
    return res.status(402).json({ error: "One city is free. Chili Pro gives you a guide for every city.", pro: true });
  }
  // Only their own finished photos: anyone else's id is dropped.
  const asked = d.places.flatMap((p) => (p.photoId ? [p.photoId] : []));
  const own = new Set(asked.length ? (await prisma.cloudPhoto.findMany({ where: { id: { in: asked }, userId, uploaded: true, contentType: { startsWith: "image/" } }, select: { id: true } })).map((p) => p.id) : []);
  const seen = new Set<string>();
  const places = d.places.filter((p) => !seen.has(p.key) && seen.add(p.key)).map((p) => ({ ...p, photoId: p.photoId && own.has(p.photoId) ? p.photoId : null }));
  const data = { city: d.city, country: d.country?.toUpperCase() ?? null, intro: d.intro || null, places, whole, ...(d.live !== undefined ? { live: d.live } : {}) };
  const g = await prisma.cityGuide.upsert({
    where: { userId_slug: { userId, slug } },
    create: { userId, slug, token: crypto.randomBytes(9).toString("hex"), ...data }, update: data,
  });
  res.json({ slug: g.slug, live: g.live, url: urlOf(g, user.username), whole, shown: visible(places, pro || whole).length, total: places.length });
});

cityGuidesApi.delete("/my-guides/:slug", requireAuth, async (req, res) => {
  await prisma.cityGuide.deleteMany({ where: { userId: me(req).userId, slug: req.params.slug } });
  res.status(204).end();
});

const withOwner = { user: { select: { id: true, displayName: true, username: true, proUntil: true, bannedAt: true } } } as const;
async function findGuide(ref: { token: string } | { username: string; slug: string }) {
  const g = "token" in ref
    ? await prisma.cityGuide.findUnique({ where: { token: ref.token }, include: withOwner })
    : await prisma.cityGuide.findFirst({ where: { slug: ref.slug, user: { username: ref.username.toLowerCase() } }, include: withOwner });
  return g && g.live && !g.user.bannedAt ? g : null;
}

const bump = (guideId: string, what: "opens" | "gets" | "saves") => {
  const day = sgDay();
  return prisma.cityGuideDay.upsert({ where: { guideId_day: { guideId, day } }, create: { guideId, day, [what]: 1 }, update: { [what]: { increment: 1 } } }).catch(() => {});
};
// One person refreshing isn't ten people, and link previews aren't people.
const once = slidingWindow(1, 24 * 3_600_000);
const BOT = /bot|crawl|spider|preview|facebookexternalhit|whatsapp|telegram|slack|discord|twitter|linkedin|embed|curl|wget|headless/i;

/** Every place in a guide, for "Keep them all" in the app. Counts as a save only when they do (POST below). */
const openGuide = async (ref: Parameters<typeof findGuide>[0], res: Response) => {
  const g = await findGuide(ref);
  if (!g) return res.status(404).json({ error: "That guide isn't shared any more." });
  const places = visible(g.places as GuidePlace[], isPro(g.user) || g.whole);
  const photos = await photoUrls(g.user.id, places);
  res.set("Cache-Control", "private, no-store").json({
    token: g.token, city: g.city, country: g.country, intro: g.intro, owner: { id: g.user.id, name: g.user.displayName ?? "Friend", username: g.user.username },
    places: places.map(({ photoId, ...p }) => ({ ...p, photo: photoId ? photos.get(photoId) ?? null : null })),
  });
};
cityGuidesApi.get("/guides/open/:token", (req, res) => openGuide({ token: req.params.token.slice(0, 40) }, res));
/** The same guide from its nicer link, /@username/<city>. */
cityGuidesApi.get("/guides/open/:username/:slug", (req, res) => openGuide({ username: req.params.username.replace(/^@/, "").slice(0, 40), slug: req.params.slug.toLowerCase().slice(0, 120) }, res));
cityGuidesApi.post("/guides/open/:token/saved", requireAuth, async (req, res) => {
  const g = await findGuide({ token: String(req.params.token).slice(0, 40) });
  if (g && g.user.id !== me(req).userId && once.take(`s|${g.id}|${me(req).userId}`)) await bump(g.id, "saves");
  res.status(204).end();
});

async function photoUrls(userId: string, places: GuidePlace[]): Promise<Map<string, string>> {
  const ids = places.flatMap((p) => (p.photoId ? [p.photoId] : []));
  if (!ids.length || !hasR2) return new Map();
  const rows = await prisma.cloudPhoto.findMany({ where: { id: { in: ids }, userId, uploaded: true }, select: { id: true, objectKey: true } });
  return new Map(await Promise.all(rows.map(async (r) => [r.id, await downloadUrl(r.objectKey)] as const)));
}

const CSS = `
@font-face{font-family:Bric;src:url(/brand/bricolage.ttf) format("truetype");font-display:swap}
*{box-sizing:border-box}html{-webkit-text-size-adjust:100%}
body{margin:0;background:#0B0807;color:#F7EEE6;font:17px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;padding-bottom:calc(116px + env(safe-area-inset-bottom))}
main{max-width:560px;margin:0 auto}
h1,h2{font-family:Bric,-apple-system,sans-serif;font-weight:600;letter-spacing:-.025em;margin:0;overflow-wrap:anywhere}
h1{font-size:clamp(44px,13vw,64px);line-height:1.02}h2{font-size:28px;line-height:1.1}
.im{width:100%;object-fit:cover;display:block;background:#1c1412}.hero{height:min(58vh,480px)}
.top{padding:26px 22px 8px}.soft{color:rgba(247,238,230,.68)}
article{padding:20px 22px}article .im{height:240px;border-radius:22px;margin-bottom:14px}
.meta{display:flex;justify-content:space-between;gap:12px;font-size:15px}.meta b{color:#FF9A9A;font-weight:600}
article h2{margin:4px 0 6px}article p{margin:0 0 4px}article a{color:inherit;text-decoration:none}
article.bare{border-top:1px solid rgba(255,236,220,.10)}
.more{margin:18px 22px;padding:28px 24px;border-radius:26px;background:#7c1624}.more h2{font-size:34px}.more p{margin:10px 0 20px}
.big{display:block;text-align:center;text-decoration:none;font-weight:600;padding:16px;border-radius:30px;background:#F7EEE6;color:#1a0c0c}
.own{display:block;text-align:center;padding:18px;color:#F7EEE6}
.bar{position:fixed;left:0;right:0;bottom:0;background:#F7EEE6;color:#1a0c0c;padding:14px 18px calc(14px + env(safe-area-inset-bottom))}
.bar div{max-width:524px;margin:0 auto;display:flex;align-items:center;gap:12px}.bar img{border-radius:13px;flex:none}
.bar span{flex:1;min-width:0;font-size:14px;line-height:1.3}.bar b{display:block;font-size:16px}
.bar a{flex:none;background:#B3202F;color:#fff;font-weight:700;text-decoration:none;border-radius:22px;padding:11px 22px}
footer{padding:20px 22px;font-size:13px;color:rgba(247,238,230,.5)}footer a{color:inherit}
@media(min-width:760px){.hero{border-radius:0 0 30px 30px}}`;

function gone(res: import("express").Response) {
  return res.status(404).set("Cache-Control", "no-store").type("html").send(shell("Chili", `<div class="top" style="padding-top:90px"><h1>This guide is private now</h1><p class="soft" style="margin:16px 0 28px">Its owner stopped sharing it. Make your own on Chili: every restaurant, café and bar you love, ready to send.</p><a class="big" href="${storeLink("guide")}">Get Chili free</a></div>`, `<meta name="robots" content="noindex">`));
}
const shell = (title: string, inner: string, meta = "") => `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#0B0807"><meta name="color-scheme" content="dark">
<link rel="icon" href="/brand/icon.jpg"><link rel="apple-touch-icon" href="/brand/icon.jpg"><title>${title}</title>${meta}<style>${CSS}</style></head><body><main>${inner}
<footer>Chili is a free iPhone app for the restaurants, cafés and bars you love. <a href="/privacy">Privacy</a> · <a href="/support">Support</a></footer></main></body></html>`;

async function page(req: Request, res: import("express").Response, g: NonNullable<Awaited<ReturnType<typeof findGuide>>>) {
  const all = visible(g.places as GuidePlace[], isPro(g.user) || g.whole);
  const web = all.slice(0, ON_WEB), more = all.length - web.length, n = all.length;
  const photos = await photoUrls(g.user.id, web);
  const who = esc(firstName(g.user.displayName)), city = esc(g.city), title = `${who}'s ${city}`;
  const count = `${n} place${n === 1 ? "" : "s"}`;
  const intro = g.intro ? esc(g.intro) : `${count} I've actually been to, with what to order.`;
  const open = `yournextspot://guide/${g.token}`, link = `${env.publicWebBase}/g/${g.token}`, url = urlOf(g, g.user.username);
  // The last one, so the picture at the top isn't straight away repeated below it.
  const hero = web.map((p) => p.photoId && photos.get(p.photoId)).filter(Boolean).at(-1);
  const cards = web.map((p) => {
    const src = p.photoId ? photos.get(p.photoId) : undefined;
    const where = [p.cuisine, p.area].filter(Boolean).map((t) => esc(String(t))).join(" · ");
    const map = p.lat != null && p.lng != null ? `https://maps.apple.com/?q=${encodeURIComponent(p.name)}&ll=${p.lat},${p.lng}` : `https://maps.apple.com/?q=${encodeURIComponent(`${p.name} ${g.city}`)}`;
    return `<article${src ? "" : ` class="bare"`}>${src ? `<img class="im" loading="lazy" src="${esc(src)}" alt="${esc(p.name)}" onerror="this.remove()">` : ""}
<div class="meta"><b>${VERDICT[p.verdict]}</b>${p.price ? `<span class="soft" aria-label="Price ${p.price} of 4">${"$".repeat(p.price)}</span>` : ""}</div>
<h2><a href="${esc(map)}">${esc(p.name)}</a></h2>${where ? `<p class="soft">${where}</p>` : ""}${p.order ? `<p>Get the ${esc(p.order.replace(/^the\s+/i, ""))}</p>` : ""}${p.note ? `<p>“${esc(p.note)}”</p>` : ""}${p.vibe ? `<p class="soft">${esc(p.vibe)}</p>` : ""}</article>`;
  }).join("");
  const get = `/g/${g.token}/get`;
  const meta = `<meta name="description" content="${count} worth your time, from ${who}."><meta property="og:site_name" content="Chili"><meta property="og:type" content="website">
<meta property="og:title" content="${title}"><meta property="og:description" content="${count} worth your time, from ${who}."><meta property="og:url" content="${esc(url)}">
<meta property="og:image" content="${env.publicWebBase}/og/invite.jpg"><meta name="twitter:card" content="summary_large_image"><meta name="robots" content="noindex">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=${open}">`;
  res.set("Cache-Control", "private, no-store").type("html").send(shell(title, `${hero ? `<img class="im hero" src="${esc(hero)}" alt="" onerror="this.remove()">` : ""}
<div class="top"${hero ? "" : ` style="padding-top:72px"`}><h1>${title}</h1><p class="soft" style="margin:14px 0 0">${intro}</p></div>${cards}
<section class="more"><h2>${more > 0 ? `${more} more, on your own map.` : "Keep these on your own map."}</h2><p>Save ${title} to Chili and find the closest one wherever you're standing.</p><a class="big" id="get" href="${get}">Get Chili free</a></section>
<a class="own" href="${open}">I have Chili, open it</a>
<div class="bar"><div><img src="/brand/icon.jpg" width="54" height="54" alt=""><span><b>${more > 0 ? `See all ${n} in Chili` : "Save this guide in Chili"}</b>Free on the App Store</span><a href="${get}" onclick="document.getElementById('get').click();return false">Get</a></div></div>${copyOnGet(link)}`, meta));
  const ua = req.get("user-agent") ?? "";
  if (ua && !BOT.test(ua) && once.take(`o|${g.id}|${req.ip}`)) await bump(g.id, "opens");
}

cityGuidesPages.get("/g/:token", async (req, res) => {
  const g = await findGuide({ token: req.params.token.replace(/[^a-f0-9]/g, "").slice(0, 40) });
  return g ? page(req, res, g) : gone(res);
});
/** The App Store button goes through here, so the owner can see their guide brought people in. */
cityGuidesPages.get("/g/:token/get", async (req, res) => {
  const g = await findGuide({ token: req.params.token.replace(/[^a-f0-9]/g, "").slice(0, 40) });
  if (g && !BOT.test(req.get("user-agent") ?? "") && once.take(`g|${g.id}|${req.ip}`)) await bump(g.id, "gets");
  res.set("Cache-Control", "no-store").redirect(302, storeLink("guide"));
});
cityGuidesPages.get("/@:username/:slug", async (req, res) => {
  const g = await findGuide({ username: req.params.username.slice(0, 40), slug: req.params.slug.toLowerCase().slice(0, 120) });
  return g ? page(req, res, g) : gone(res);
});
