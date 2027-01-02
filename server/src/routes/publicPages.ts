import { Router, type Request } from "express";
import crypto from "node:crypto";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { guideCities, guideFor, cityKey } from "../lib/guide.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { stickerSvg, storySvg, toPng } from "../lib/stickerArt.js";
import { cityIn, linkKind, placeNames } from "../lib/linkReader.js";
import { readLink } from "../lib/linkFetch.js";
import { venuePageHtml } from "../lib/venuePageHtml.js";
import { liveVenuePages, venuePage } from "../data/venuePages.js";
import { APP_STORE_ID, brandPage, esc, storeLink } from "./pages.js";

/**
 * The public side of Chili's growth loops:
 * - /l/<token>      G2 a shared list ("Steal my list"), with Save all to Chili
 * - /best, /best/<city>  G3 city pages Google can find: Chili people's favourites plus the big lists
 * - /loved/<id>     G4 "Loved on Chili" kit for a venue: sticker and story images, QR
 * - /cafe/<slug>    a café's free page (Dubai pilot): a preview until the café says yes
 * - /h/<token>      G8 someone's Hot Takes card, with Get your Hot Takes
 * - /sitemap.xml, /robots.txt
 * And under /api/native: GET /places/loved, POST /hottakes/share, POST /links/read.
 * Public pages never show a person's visits, dates, notes or companions; counts come from 3+ different people.
 */
export const publicPagesRouter = Router();
export const publicApiRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

export const LOVED_MIN = 3;
const KIND_LABEL: Record<string, string> = { restaurant: "Restaurants", coffee: "Cafés", bar: "Bars" };

const base = (req: Request) => env.publicWebBase || `https://${req.get("host")}`;
const ogMeta = (o: { title: string; desc: string; url: string; image?: string; index?: boolean; appArg?: string }) => `
<meta property="og:site_name" content="Chili"><meta property="og:title" content="${o.title}"><meta property="og:description" content="${o.desc}">
<meta property="og:type" content="website"><meta property="og:url" content="${o.url}">
${o.image ? `<meta property="og:image" content="${o.image}"><meta name="twitter:card" content="summary_large_image">` : ""}
<meta name="description" content="${o.desc}">
${o.index ? `<link rel="canonical" href="${o.url}">` : `<meta name="robots" content="noindex">`}
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}${o.appArg ? `, app-argument=${o.appArg}` : ""}">`;

type Place = { name?: string; experience?: string; cuisine?: string | null; area?: string | null; city?: string | null; lat?: number | null; lng?: number | null };
const mapsLink = (p: Place) => p.lat != null && p.lng != null ? `https://maps.apple.com/?q=${encodeURIComponent(p.name ?? "")}&ll=${p.lat},${p.lng}` : `https://maps.apple.com/?q=${encodeURIComponent(`${p.name ?? ""} ${p.city ?? ""}`)}`;
const listCss = `<style>
ol.list{list-style:none;padding:0;margin:26px 0 0}
ol.list li{display:flex;gap:14px;align-items:center;padding:14px 0;border-top:1px solid rgba(255,236,220,.10)}
ol.list .n{flex:none;width:30px;height:30px;border-radius:15px;background:rgba(240,67,58,.16);color:#FF9A6E;font-weight:700;font-size:14px;display:flex;align-items:center;justify-content:center}
ol.list a{color:inherit;text-decoration:none;flex:1;min-width:0} ol.list b{display:block;font-size:17px;color:#F7EEE6}
ol.list span{display:block;font-size:14px;color:rgba(247,238,230,.6)} h2{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:24px;margin:34px 0 0}
</style>`;
const row = (i: number, p: Place, extra = "") => {
  const line = [p.cuisine, [p.area, p.city].filter(Boolean).join(", ")].filter(Boolean).map((t) => esc(String(t))).join(" · ");
  return `<li><span class="n">${i}</span><a href="${mapsLink(p)}"><b>${esc(p.name ?? "")}</b><span>${line}${extra}</span></a></li>`;
};

// ---------- G2 shared list ----------

publicPagesRouter.get("/l/:token", async (req, res) => {
  const token = req.params.token.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 40);
  const l = await prisma.placeList.findUnique({
    where: { shareToken: token },
    include: { items: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], take: 200 }, user: { select: { displayName: true, bannedAt: true } } },
  }).catch(() => null);
  if (!l || !l.shared || l.user.bannedAt) {
    return res.status(404).set("Cache-Control", "no-store").type("html").send(brandPage("Chili", `
<p class="kick">Chili</p><h1>This list is <span class="hot">private</span> now</h1>
<p>Its owner stopped sharing it. Chili keeps every restaurant, café and bar you love, and lists worth stealing.</p>
<a class="btn ember" href="${storeLink("list")}">Get Chili on the App Store</a>`, `<meta name="robots" content="noindex">`));
  }
  const first = esc((l.user.displayName ?? "").trim().split(/\s+/)[0] || "A friend");
  const name = esc(l.name);
  const n = l.items.length;
  const appLink = `yournextspot://list/${token}`;
  const title = `${first}'s list: ${name}`;
  const desc = `${n} place${n === 1 ? "" : "s"} worth stealing. Save them all to Chili in one tap.`;
  res.set("Cache-Control", "public, max-age=120").type("html").send(brandPage(title, `
<p class="kick">${first}'s list on Chili</p>
<h1><span class="hot">${name}</span></h1>
<p>${desc}</p>
<a class="btn ember" href="${appLink}">Save all to Chili</a>
<a class="btn glass" href="${storeLink("list")}">Get Chili on the App Store</a>
<ol class="list">${l.items.map((it, i) => row(i + 1, it.place as Place)).join("")}</ol>`, listCss + ogMeta({ title, desc, url: `${base(req)}/l/${token}`, image: `${base(req)}/og/invite.jpg`, appArg: appLink })));
});

// ---------- G3 city pages ----------

const titleCase = (s: string) => s.replace(/\b\p{L}/gu, (c) => c.toUpperCase());
const slugOf = (city: string) => cityKey(city).replace(/\s+/g, "-");
const citySlugToName = (slug: string) => slug.replace(/-/g, " ");

/** Places at least LOVED_MIN different people rated Would go back or Obsessed in this city, most people first. */
export async function chiliFavourites(city: string, limit = 30) {
  const rows = await prisma.$queryRaw<{ name: string; kind: string | null; cuisine: string | null; area: string | null; lat: number | null; lng: number | null; people: number }[]>`
    SELECT MAX("customName") AS name, MAX("customCategory"::text) AS kind, MAX("customCuisine") AS cuisine, MAX("customArea") AS area,
           AVG(lat) AS lat, AVG(lng) AS lng, COUNT(DISTINCT "userId")::int AS people
    FROM "VisitEntry"
    WHERE lower(city) = lower(${city}) AND verdict >= 4 AND "customName" IS NOT NULL AND NOT "justMe"
    GROUP BY COALESCE("applePlaceId", lower("customName"))
    HAVING COUNT(DISTINCT "userId") >= ${LOVED_MIN}
    ORDER BY people DESC, name ASC LIMIT ${limit}`;
  return rows;
}

/** Cities with enough on them for a page worth finding (thin pages hurt search ranking). */
let worthCache: { at: number; cities: string[] } | null = null;
function worthyCities(): string[] {
  if (worthCache && Date.now() - worthCache.at < 3_600_000) return worthCache.cities;
  const cities = guideCities().filter((c) => guideFor(c).length >= 5).sort();
  worthCache = { at: Date.now(), cities };
  return cities;
}

publicPagesRouter.get("/best", async (req, res) => {
  const cities = worthyCities();
  res.set("Cache-Control", "public, max-age=3600").type("html").send(brandPage("The best restaurants, cafés and bars by city", `
<p class="kick">Chili city guides</p>
<h1>Where to eat and drink, <span class="hot">city by city</span></h1>
<p>Chili people's favourites next to the lists that matter, from MICHELIN to the World's 50 Best, and the places locals go.</p>
<ol class="list">${cities.map((c, i) => `<li><span class="n">${i + 1}</span><a href="/best/${slugOf(c)}"><b>${esc(titleCase(c))}</b></a></li>`).join("")}</ol>
<a class="btn ember" href="${storeLink("city")}">Get Chili on the App Store</a>`, listCss + ogMeta({ title: "Chili city guides", desc: "The best restaurants, cafés and bars in every city, by the people who eat there.", url: `${base(req)}/best`, index: true })));
});

publicPagesRouter.get("/best/:city", async (req, res) => {
  const slug = req.params.city.toLowerCase().replace(/[^\p{L}\p{N}-]/gu, "").slice(0, 60);
  const cityName = citySlugToName(slug);
  const guide = guideFor(cityName).slice(0, 45);
  const loved = await chiliFavourites(cityName).catch(() => []);
  if (guide.length === 0 && loved.length === 0) return res.status(404).type("html").send(brandPage("Chili", `<h1>No guide for this city <span class="hot">yet</span></h1><p>Chili works anywhere. Log your favourites and this page fills up.</p><a class="btn ember" href="${storeLink("city")}">Get Chili</a>`, `<meta name="robots" content="noindex">`));
  const City = esc(titleCase(cityName));
  const byKind = (kind: string) => guide.filter((g) => g.kind === kind);
  const sections = ["restaurant", "coffee", "bar"].map((k) => {
    const items = byKind(k).slice(0, 15);
    if (!items.length) return "";
    return `<h2>${KIND_LABEL[k]}: big lists and local favourites</h2><ol class="list">${items.map((g, i) => row(i + 1, { name: g.name, city: titleCase(cityName) }, ` · ${esc(g.line)}`)).join("")}</ol>`;
  }).join("");
  const lovedHtml = loved.length ? `<h2>Loved by Chili people</h2><ol class="list">${loved.map((p, i) => row(i + 1, { ...p, name: p.name, city: titleCase(cityName) }, ` · ${p.people} people would go back`)).join("")}</ol>` : "";
  const title = `The best restaurants, cafés and bars in ${City}`;
  const desc = `Where to eat and drink in ${City}: Chili people's favourites, the MICHELIN and 50 Best lists, and where locals go.`;
  const ld = { "@context": "https://schema.org", "@type": "ItemList", name: title, itemListElement: [...loved.map((p) => p.name), ...guide.map((g) => g.name)].slice(0, 50).map((n, i) => ({ "@type": "ListItem", position: i + 1, name: n })) };
  res.set("Cache-Control", "public, max-age=3600").type("html").send(brandPage(title, `
<p class="kick">Chili city guide</p>
<h1>The best of <span class="hot">${City}</span></h1>
<p>${desc}</p>
<a class="btn ember" href="${storeLink("city")}">Get Chili on the App Store</a>
${lovedHtml}${sections}
<p style="margin-top:28px">${Object.entries(KIND_TOPICS).filter(([, t]) => byKind(t.kind).length > 0).map(([k, t]) => `<a href="/best/${slug}/${k}" style="color:#FF9A6E;margin-right:16px">Best ${t.noun}</a>`).join("")}<a href="/best" style="color:#FF9A6E">More cities</a></p>`, listCss + ogMeta({ title, desc, url: `${base(req)}/best/${slug}`, index: true }) + `<script type="application/ld+json">${JSON.stringify(ld).replace(/</g, "\\u003c")}</script>`));
});

// ---------- N12 topic pages: "best cocktail bars in London", "best ramen in Singapore" ----------

/** Kind pages, from the big lists plus Chili people's favourites. */
const KIND_TOPICS: Record<string, { kind: string; title: (city: string) => string; noun: string }> = {
  restaurants: { kind: "restaurant", title: (c) => `The best restaurants in ${c}`, noun: "restaurants" },
  cafes: { kind: "coffee", title: (c) => `The best cafés and coffee in ${c}`, noun: "cafés" },
  bars: { kind: "bar", title: (c) => `The best bars and cocktail bars in ${c}`, noun: "bars" },
};
/** A topic page needs this many places, or it stays out of the sitemap and says noindex (thin pages hurt ranking). */
export const TOPIC_MIN = 5;
const cuisineSlug = (c: string) => c.toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");

/** Places at least LOVED_MIN people loved in this city, for one kind or one cuisine. */
async function lovedOnTopic(city: string, by: { kind?: string; cuisine?: string }, limit = 30) {
  const rows = await chiliFavourites(city, 200).catch(() => []);
  return rows.filter((r) => (by.kind ? (r.kind ?? "restaurant") === by.kind : true) && (by.cuisine ? cuisineSlug(r.cuisine ?? "") === by.cuisine : true)).slice(0, limit);
}

/** Cuisine pages worth having, per city: cuisines with at least TOPIC_MIN loved places. Refreshed hourly. */
let cuisineCache: { at: number; pages: { city: string; slug: string; label: string }[] } | null = null;
async function cuisinePages() {
  if (cuisineCache && Date.now() - cuisineCache.at < 3_600_000) return cuisineCache.pages;
  const rows = await prisma.$queryRaw<{ city: string; cuisine: string; n: number }[]>`
    SELECT lower(city) AS city, lower("customCuisine") AS cuisine, COUNT(*)::int AS n FROM (
      SELECT city, MAX("customCuisine") AS "customCuisine" FROM "VisitEntry"
      WHERE verdict >= 4 AND city IS NOT NULL AND "customCuisine" IS NOT NULL AND "customName" IS NOT NULL AND NOT "justMe"
      GROUP BY city, COALESCE("applePlaceId", lower("customName"))
      HAVING COUNT(DISTINCT "userId") >= ${LOVED_MIN}
    ) p GROUP BY 1, 2 HAVING COUNT(*) >= ${TOPIC_MIN}`.catch(() => []);
  const pages = rows.map((r) => ({ city: r.city, slug: cuisineSlug(r.cuisine), label: r.cuisine })).filter((p) => p.slug && !KIND_TOPICS[p.slug]);
  cuisineCache = { at: Date.now(), pages };
  return pages;
}

publicPagesRouter.get("/best/:city/:topic", async (req, res) => {
  const slug = req.params.city.toLowerCase().replace(/[^\p{L}\p{N}-]/gu, "").slice(0, 60);
  const topic = req.params.topic.toLowerCase().replace(/[^a-z0-9-]/g, "").slice(0, 40);
  const cityName = citySlugToName(slug);
  const City = esc(titleCase(cityName));
  const kindTopic = KIND_TOPICS[topic];
  const guide = kindTopic ? guideFor(cityName, kindTopic.kind).slice(0, 30) : [];
  const loved = await lovedOnTopic(cityName, kindTopic ? { kind: kindTopic.kind } : { cuisine: topic });
  const total = guide.length + loved.length;
  if (total === 0) return res.status(404).type("html").send(brandPage("Chili", `<h1>Nothing here <span class="hot">yet</span></h1><p>Chili works anywhere. Log your favourites and this page fills up.</p><a class="btn ember" href="/best/${esc(slug)}">The best of ${City}</a>`, `<meta name="robots" content="noindex">`));
  const label = kindTopic ? kindTopic.noun : esc(topic.replace(/-/g, " "));
  const title = kindTopic ? kindTopic.title(titleCase(cityName)) : `The best ${label} in ${titleCase(cityName)}`;
  const desc = `The best ${label} in ${titleCase(cityName)}, picked by people who actually go${guide.length ? ", next to the big lists and local favourites" : ""}.`;
  const lovedHtml = loved.length ? `<h2>Loved by Chili people</h2><ol class="list">${loved.map((p, i) => row(i + 1, { ...p, city: titleCase(cityName) }, ` · ${p.people} people would go back`)).join("")}</ol>` : "";
  const guideHtml = guide.length ? `<h2>Big lists and local favourites</h2><ol class="list">${guide.map((g, i) => row(i + 1, { name: g.name, city: titleCase(cityName) }, ` · ${esc(g.line)}`)).join("")}</ol>` : "";
  const others = Object.entries(KIND_TOPICS).filter(([k]) => k !== topic).map(([k, t]) => `<a href="/best/${esc(slug)}/${k}" style="color:#FF9A6E;margin-right:16px">${t.noun[0].toUpperCase()}${t.noun.slice(1)}</a>`).join("");
  const ld = { "@context": "https://schema.org", "@type": "ItemList", name: title, itemListElement: [...loved.map((p) => p.name), ...guide.map((g) => g.name)].slice(0, 50).map((n, i) => ({ "@type": "ListItem", position: i + 1, name: n })) };
  res.set("Cache-Control", "public, max-age=3600").type("html").send(brandPage(esc(title), `
<p class="kick">Chili city guide</p>
<h1>The best ${label} in <span class="hot">${City}</span></h1>
<p>${esc(desc)}</p>
<a class="btn ember" href="${storeLink(`topic-${topic}`.slice(0, 30))}">Get Chili on the App Store</a>
${lovedHtml}${guideHtml}
<p style="margin-top:28px"><a href="/best/${esc(slug)}" style="color:#FF9A6E;margin-right:16px">All of ${City}</a>${others}</p>`,
    listCss + ogMeta({ title: esc(title), desc: esc(desc), url: `${base(req)}/best/${slug}/${topic}`, index: total >= TOPIC_MIN }) + `<script type="application/ld+json">${JSON.stringify(ld).replace(/</g, "\\u003c")}</script>`));
});

publicPagesRouter.get("/sitemap.xml", async (req, res) => {
  const b = base(req);
  const kindUrls = worthyCities().flatMap((c) => Object.entries(KIND_TOPICS).filter(([, t]) => guideFor(c, t.kind).length >= TOPIC_MIN).map(([k]) => `${b}/best/${slugOf(c)}/${k}`));
  const cuisineUrls = (await cuisinePages()).map((p) => `${b}/best/${slugOf(p.city)}/${p.slug}`);
  const urls = [`${b}/`, `${b}/merch`, `${b}/press`, `${b}/creators`, `${b}/best`, ...worthyCities().map((c) => `${b}/best/${slugOf(c)}`), ...kindUrls, ...cuisineUrls, ...liveVenuePages().map((v) => `${b}/cafe/${v.slug}`)];
  res.type("application/xml").set("Cache-Control", "public, max-age=86400").send(`<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${urls.map((u) => `<url><loc>${esc(u)}</loc><changefreq>weekly</changefreq></url>`).join("")}</urlset>`);
});

publicPagesRouter.get("/robots.txt", (req, res) => {
  res.type("text/plain").send(`User-agent: *\nAllow: /best\nAllow: /press\nAllow: /creators\nAllow: /cafe/\nDisallow: /invite/\nDisallow: /o/\nDisallow: /t/\nDisallow: /u/\nDisallow: /l/\nDisallow: /h/\nDisallow: /api/\nSitemap: ${base(req)}/sitemap.xml\n`);
});

// ---------- Café pages (Dubai pilot) ----------

publicPagesRouter.get("/cafe/:slug", (req, res) => {
  const v = venuePage(req.params.slug.toLowerCase());
  if (!v) return res.status(404).type("html").send(brandPage("Chili", `<h1>No page here <span class="hot">yet</span></h1><p>Chili keeps every restaurant, café and bar you love.</p><a class="btn ember" href="${storeLink("cafe")}">Get Chili</a>`, `<meta name="robots" content="noindex">`));
  res.set("Cache-Control", v.status === "live" ? "public, max-age=600" : "no-store").type("html").send(venuePageHtml(v, base(req), storeLink(`cafe-${v.slug}`.slice(0, 30))));
});

// ---------- G4 Loved on Chili ----------

export const lovedId = (key: string) => Buffer.from(key, "utf8").toString("base64url");
const keyFromId = (id: string) => { try { return Buffer.from(id.slice(0, 400), "base64url").toString("utf8"); } catch { return ""; } };

/** How many different people called this place Obsessed, its name and city. */
/**
 * How many people called a place Obsessed. Nobody whose account is private, who keeps their visits to themselves or who is
 * banned counts, and under three it's 0: one or two would say who.
 */
export async function lovedInfo(key: string) {
  if (!key) return null;
  const rows = await prisma.visitEntry.findMany({
    where: { applePlaceId: key, verdict: 5, justMe: false, user: { shareVisits: true, bannedAt: null, OR: [{ account: null }, { account: { not: "private" } }] } }, select: { userId: true, customName: true, city: true }, orderBy: { createdAt: "desc" }, take: 2000,
  });
  const people = new Set(rows.map((r) => r.userId)).size;
  const loved = people >= LOVED_MIN;
  return { obsessed: loved ? people : 0, name: rows[0]?.customName ?? "", city: rows[0]?.city ?? null, loved };
}

const lovedFor = async (req: Request) => {
  const key = keyFromId(req.params.id);
  const info = await lovedInfo(key).catch(() => null);
  return info?.loved && info.name ? { key, ...info } : null;
};

publicPagesRouter.get("/loved/:id", async (req, res) => {
  const info = await lovedFor(req);
  if (!info) return res.status(404).type("html").send(brandPage("Chili", `<h1>Not loved <span class="hot">yet</span></h1><p>When three or more Chili people call a place Obsessed, it gets its own page here.</p><a class="btn ember" href="${storeLink("venue")}">Get Chili</a>`, `<meta name="robots" content="noindex">`));
  const name = esc(info.name);
  const url = `${base(req)}/loved/${req.params.id}`;
  res.set("Cache-Control", "public, max-age=600").type("html").send(brandPage(`${info.name} is loved on Chili`, `
<p class="kick">Loved on Chili</p>
<h1><span class="hot">${name}</span></h1>
<p>${info.obsessed} people on Chili called it Obsessed, the top of our five verdicts${info.city ? `, in ${esc(info.city)}` : ""}.</p>
<div class="stats"><div><b>${info.obsessed}</b><span>Obsessed</span></div></div>
<a class="btn ember" href="${storeLink("venue")}">Rate it on Chili</a>
<h2 style="font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:22px;margin:36px 0 6px">Run this place?</h2>
<p>Put the sticker in your window or post the story. Both carry a code your guests can scan.</p>
<a class="btn glass" href="/loved/${req.params.id}/story.png" download>Instagram story</a>
<a class="btn glass" href="/loved/${req.params.id}/sticker.png" download>Window sticker</a>`, ogMeta({ title: `${name} is loved on Chili`, desc: `${info.obsessed} people called it Obsessed.`, url, image: `${url}/sticker.png`, index: true })));
});

const artCache = new Map<string, { png: Buffer; at: number }>();
for (const kind of ["sticker", "story"] as const) {
  publicPagesRouter.get(`/loved/:id/${kind}.png`, async (req, res) => {
    const info = await lovedFor(req);
    if (!info) return res.status(404).end();
    const ck = `${kind}:${info.key}:${info.obsessed}`;
    let hit = artCache.get(ck);
    if (!hit) {
      const input = { name: info.name, city: info.city, obsessed: info.obsessed, url: `${base(req)}/loved/${req.params.id}` };
      hit = { png: toPng(kind === "sticker" ? stickerSvg(input) : storySvg(input)), at: Date.now() };
      if (artCache.size > 200) artCache.clear();
      artCache.set(ck, hit);
    }
    res.type("png").set("Cache-Control", "public, max-age=3600").set("Content-Disposition", `inline; filename="chili-${kind}.png"`).send(hit.png);
  });
}

publicApiRouter.get("/places/loved", requireAuth, async (req, res) => {
  const key = String(req.query.key ?? "").slice(0, 260);
  const info = await lovedInfo(key);
  if (!info) return res.status(400).json({ error: "Which place?" });
  res.set("Cache-Control", "private, max-age=600").json({ loved: info.loved, obsessed: info.obsessed, url: info.loved ? `${env.publicWebBase}/loved/${lovedId(key)}` : null });
});

// ---------- G8 Hot Takes ----------

const hotTakes = z.object({
  title: z.string().trim().min(1).max(80),
  line: z.string().trim().max(200).default(""),
  typeKey: z.string().trim().max(40).default(""),
  stats: z.object({ spots: z.number().int().min(0).max(100000), cities: z.number().int().min(0).max(1000), countries: z.number().int().min(0).max(300) }),
  top: z.array(z.object({ name: z.string().trim().min(1).max(120), city: z.string().trim().max(80).nullable().optional() })).max(5).default([]),
});
const shareTries = slidingWindow(30, 24 * 3_600_000, "public.hotTakesShare");

publicApiRouter.post("/hottakes/share", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = hotTakes.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Couldn't read your Hot Takes." });
  if ([body.data.title, body.data.line, ...body.data.top.map((t) => t.name)].some(isObjectionable)) return res.status(400).json(BLOCKED);
  if (!shareTries.take(userId)) return res.status(429).json(TOO_MANY);
  const year = new Date().getUTCFullYear();
  const existing = await prisma.hotTakesShare.findUnique({ where: { userId_year: { userId, year } } });
  const token = existing?.token ?? crypto.randomBytes(9).toString("base64url");
  await prisma.hotTakesShare.upsert({
    where: { userId_year: { userId, year } },
    create: { token, userId, year, data: body.data }, update: { data: body.data },
  });
  res.json({ url: `${env.publicWebBase}/h/${token}`, token });
});

publicPagesRouter.get("/h/:token", async (req, res) => {
  const token = req.params.token.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 40);
  const h = await prisma.hotTakesShare.findUnique({ where: { token }, include: { user: { select: { displayName: true, bannedAt: true } } } }).catch(() => null);
  if (!h || h.user.bannedAt) return res.status(404).type("html").send(brandPage("Chili", `<h1>These Hot Takes have <span class="hot">cooled</span></h1><p>Get Chili and make your own.</p><a class="btn ember" href="${storeLink("hottakes")}">Get Chili</a>`, `<meta name="robots" content="noindex">`));
  const d = h.data as z.infer<typeof hotTakes>;
  const first = esc((h.user.displayName ?? "").trim().split(/\s+/)[0] || "Someone");
  const title = `${first}'s Hot Takes ${h.year}`;
  const desc = `${d.stats.spots} spots, ${d.stats.cities} cit${d.stats.cities === 1 ? "y" : "ies"}. ${d.title}.`;
  const appLink = `yournextspot://hottakes?ref=${token}`;
  res.set("Cache-Control", "public, max-age=300").type("html").send(brandPage(title, `
<p class="kick">${first}'s Hot Takes ${h.year}</p>
<h1><span class="hot">${esc(d.title)}</span></h1>
${d.line ? `<p>${esc(d.line)}</p>` : ""}
<div class="stats"><div><b>${d.stats.spots}</b><span>spots</span></div><div><b>${d.stats.cities}</b><span>cities</span></div><div><b>${d.stats.countries}</b><span>countries</span></div></div>
${d.top.length ? `<h2>The year's best</h2><ol class="list">${d.top.map((t, i) => row(i + 1, { name: t.name, city: t.city ?? null })).join("")}</ol>` : ""}
<a class="btn ember" href="${storeLink("hottakes")}">Get your Hot Takes</a>
<a class="btn glass" href="${appLink}">I have Chili, open it</a>`, listCss + ogMeta({ title, desc, url: `${base(req)}/h/${token}`, image: `${base(req)}/og/invite.jpg`, appArg: appLink })));
});

// ---------- G1 link reader ----------

const readTries = slidingWindow(60, 24 * 3_600_000, "public.linkReads");

publicApiRouter.post("/links/read", requireAuth, async (req, res) => {
  const body = z.object({ url: z.string().trim().url().max(2000) }).safeParse(req.body);
  if (!body.success || !linkKind(body.data.url)) return res.status(400).json({ error: "That link can't be read." });
  if (!readTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
  const got = await readLink(body.data.url);
  res.json({ kind: got.kind, caption: got.caption.slice(0, 2000), author: got.author, thumbnail: got.thumbnail, names: placeNames(got.caption), city: cityIn(got.caption, guideCities()) });
});
