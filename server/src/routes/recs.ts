import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { buzzLine, matchBuzz, servesWhat, suitsHour, trustedRating, wordLines } from "../lib/buzz.js";
import { allFeeds, buzzFor } from "../lib/buzzJob.js";
import { geminiGrounded, geminiJson, spend } from "../lib/gemini.js";
import { feedsFor } from "../lib/buzz.js";
import { brandKey } from "../lib/placeMatch.js";
import { blockedIds } from "../lib/social.js";

/**
 * Smart picks for "Surprise me". The phone sends nearby candidates (from Apple Maps, free) and a summary of the
 * person's taste; we answer with the best few, best first, each with a reason.
 * 1. What each place actually is: Gemini Flash-Lite tags every venue once (setting, price tier, vibe, cuisine,
 *    who goes, chain, how well known) and we keep our own tags for everyone. Only untagged places cost anything.
 * 2. Quality gate: kiosks, vending machines and food courts never; mall units and chains only for people who like them.
 * 3. Taste: price, setting, vibe and cuisine learnt from what you loved and disliked, onboarding answers and
 *    every "Not for me".
 * 4. People like you: others who loved the places you loved, and what else they loved nearby.
 * 5. A live Google check on the final few (not stored; capped per day): a rating trusted by how many people gave it,
 *    and Google's own facts on whether it serves coffee, breakfast or drinks, so a dumpling house never wins a coffee pick.
 * 6. Talked about: venues the city's food press and blogs wrote up lately (see lib/buzz.ts), with a link to the article.
 * 7. Looks: how photogenic and design-led a place is (the Instagram factor), weighed by how much you go for that.
 * Also: GET /recs/buzz (what's being written about in a city) and POST /recs/word (a live "what people are saying",
 * grounded in Google Search, shown only to the person who asked and never stored).
 * Mounted under /native.
 */
export const recsRouter = Router();
const me = (req: Request) => (req as Request & { auth?: AuthPayload }).auth!;

const cand = z.object({
  key: z.string().min(1).max(200),
  name: z.string().min(1).max(200),
  lat: z.number(), lng: z.number(),
  kind: z.string().max(40).default(""),       // restaurant | coffee | bar
  cuisine: z.string().max(60).default(""),
  area: z.string().max(80).default(""),
  website: z.boolean().default(false),
});
type Cand = z.infer<typeof cand>;

const body = z.object({
  city: z.string().max(80).default(""),
  candidates: z.array(cand).min(1).max(40),
  loved: z.array(cand).max(8).default([]),
  disliked: z.array(cand).max(6).default([]),
  prefs: z.object({
    budget: z.enum(["everyday", "treat", "mix"]).default("mix"),
    newcomer: z.boolean().default(false),
    style: z.enum(["gems", "classics", "mix"]).default("mix"),
    // "aesthetic" = good-looking, design-led places matter a lot to this person.
    looks: z.enum(["aesthetic", "any"]).default("any"),
  }).default({}),
  notForMe: z.object({
    tooCasual: z.number().int().min(0).default(0),
    mall: z.number().int().min(0).default(0),
    pricey: z.number().int().min(0).default(0),
    cuisines: z.array(z.string().max(60)).max(12).default([]),
  }).default({}),
  rejected: z.array(z.string().max(200)).max(200).default([]),
  // Names behind "Not for me" taps: every outlet of that place is skipped, not just the one tapped.
  rejectedNames: z.array(z.string().max(200)).max(200).default([]),
  // What this pick is for: restaurant | coffee | bar | breakfast | brunch | lunch | dinner (empty = anything).
  want: z.string().max(20).default(""),
  // date | friends | solo | work | family | group | quick (empty = no particular occasion).
  occasion: z.string().max(20).default(""),
  // Skip places Google says are closed right now.
  openNow: z.boolean().default(false),
  // The phone's local hour: without an explicit coffee/bar/restaurant want, only kinds that suit it (no bar at 9 am).
  hour: z.number().int().min(0).max(23).optional(),
});

type Tag = {
  key: string; name: string; city: string; setting: string; priceTier: number; vibes: string[]; cuisine: string; crowd: string;
  chain: boolean; reputation: number; blurb: string; aesthetic: number; signature: string; bestFor: string[]; version: number;
};
const TAG_VERSION = 2;
const BEST_FOR = ["date", "friends", "solo", "work", "family", "group", "quick"];

const SETTINGS = ["hawker", "food_court", "mall", "standalone", "hotel", "destination", "kiosk"];
const VIBES = ["aesthetic", "design-led", "cosy", "date-night", "lively", "casual", "upscale", "hidden-gem", "institution", "family", "work-friendly", "view", "outdoor", "late-night", "quick-bite"];

/** Tags the places we haven't seen yet (or tagged before looks and what-to-order existed), in one Gemini call. */
async function tagMissing(places: Cand[], city: string): Promise<void> {
  if (!env.geminiApiKey || places.length === 0) return;
  if (!(await spend("recs-tag", env.recsAiDailyCap))) return;
  const list = places.map((p, i) => `${i + 1}. key=${p.key} | ${p.name} | ${p.kind}${p.cuisine ? ", " + p.cuisine : ""} | ${p.area}, ${city}`).join("\n");
  const prompt = `You describe food and drink venues for a recommendation app. For each venue below, use what you know
about it if you recognise it; otherwise infer carefully from its name, kind and area. Be honest: reputation 0 and
aesthetic 0 if you don't know it.
- setting: one of ${SETTINGS.join(", ")} (mall = a unit inside a shopping mall; kiosk = vending machine, stall cart, takeaway counter; destination = a place people travel for)
- priceTier: 1 cheap, 2 moderate, 3 pricey, 4 very expensive (for that city)
- vibes: up to 3 of ${VIBES.join(", ")}
- cuisine: short, e.g. "Japanese", "Specialty coffee", "Cocktails", "Hawker"
- crowd: locals, mixed or visitors
- chain: true if it's a chain or franchise with many branches
- reputation: 0 unknown, 1 known locally, 2 well regarded, 3 acclaimed (awards, guides, famous)
- aesthetic: how good it looks and photographs: 0 plain or unknown, 1 nice, 2 design-led and photogenic, 3 an Instagram favourite people go to for the look
- signature: the dish or drink it's known for, max 5 words, "" if unsure
- bestFor: up to 2 of ${BEST_FOR.join(", ")}
- blurb: max 12 words, plain and specific
Venues:
${list}`;
  const schema = {
    type: "ARRAY",
    items: {
      type: "OBJECT",
      properties: {
        key: { type: "STRING" }, setting: { type: "STRING", enum: SETTINGS }, priceTier: { type: "INTEGER" },
        vibes: { type: "ARRAY", items: { type: "STRING" } }, cuisine: { type: "STRING" }, crowd: { type: "STRING" },
        chain: { type: "BOOLEAN" }, reputation: { type: "INTEGER" }, aesthetic: { type: "INTEGER" }, signature: { type: "STRING" },
        bestFor: { type: "ARRAY", items: { type: "STRING" } }, blurb: { type: "STRING" },
      },
      required: ["key", "setting", "priceTier", "vibes", "cuisine", "crowd", "chain", "reputation", "aesthetic", "signature", "bestFor", "blurb"],
    },
  };
  const rows = (await geminiJson<Partial<Tag>[]>(prompt, schema, { timeoutMs: 20_000 })) ?? [];
  const byKey = new Map(places.map((p) => [p.key, p]));
  for (const t of rows) {
    const p = t.key ? byKey.get(t.key) : undefined;
    if (!p) continue;
    const tag = {
      name: p.name.slice(0, 200), city: city.slice(0, 80),
      setting: SETTINGS.includes(t.setting ?? "") ? t.setting! : "standalone",
      priceTier: Math.min(4, Math.max(1, Math.round(t.priceTier ?? 2))),
      vibes: (t.vibes ?? []).filter((v) => VIBES.includes(v)).slice(0, 3),
      cuisine: (t.cuisine ?? "").slice(0, 60), crowd: ["locals", "mixed", "visitors"].includes(t.crowd ?? "") ? t.crowd! : "mixed",
      chain: !!t.chain, reputation: Math.min(3, Math.max(0, Math.round(t.reputation ?? 0))), blurb: (t.blurb ?? "").slice(0, 120),
      aesthetic: Math.min(3, Math.max(0, Math.round(t.aesthetic ?? 0))), signature: (t.signature ?? "").slice(0, 60),
      bestFor: (t.bestFor ?? []).filter((b) => BEST_FOR.includes(b)).slice(0, 2), version: TAG_VERSION,
    };
    await prisma.placeTag.upsert({ where: { key: p.key }, create: { key: p.key, ...tag }, update: { ...tag, taggedAt: new Date() } });
  }
}

type GoogleFacts = {
  rating: number; count: number; priceLevel?: string; openNow?: boolean; closed: boolean; mapsUri?: string;
  servesCoffee?: boolean; servesBreakfast?: boolean; servesBrunch?: boolean; servesLunch?: boolean; servesDinner?: boolean;
  servesBeer?: boolean; servesWine?: boolean; servesCocktails?: boolean; outdoorSeating?: boolean;
};

const GOOGLE_FIELDS = ["displayName", "rating", "userRatingCount", "priceLevel", "businessStatus", "googleMapsUri", "currentOpeningHours.openNow",
  "servesCoffee", "servesBreakfast", "servesBrunch", "servesLunch", "servesDinner", "servesBeer", "servesWine", "servesCocktails", "outdoorSeating"]
  .map((f) => `places.${f}`).join(",");

/**
 * Google's live facts for one place: rating and how many gave it, price, open now, what it serves.
 * Shown with Google's name and never stored (Places terms). Text Search Enterprise + Atmosphere, capped per day.
 */
async function googleFacts(p: Cand): Promise<GoogleFacts | null> {
  if (!env.googlePlacesKey || !(await spend("google-rating", env.googleRatingsDailyCap))) return null;
  try {
    const r = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": GOOGLE_FIELDS },
      body: JSON.stringify({ textQuery: p.name, maxResultCount: 1, locationBias: { circle: { center: { latitude: p.lat, longitude: p.lng }, radius: 150 } } }),
      signal: AbortSignal.timeout(6000),
    });
    if (!r.ok) return null;
    const d = (await r.json()) as { places?: (Omit<GoogleFacts, "rating" | "count" | "closed" | "openNow" | "mapsUri"> & {
      displayName?: { text?: string }; rating?: number; userRatingCount?: number; businessStatus?: string; googleMapsUri?: string;
      currentOpeningHours?: { openNow?: boolean };
    })[] };
    const g = d.places?.[0];
    if (!g) return null;
    // Only trust it if Google found the same venue, not a namesake down the road.
    const a = nameKey(p.name), b = nameKey(g.displayName?.text ?? "");
    if (!a || !b || !(a === b || a.startsWith(b) || b.startsWith(a))) return null;
    return {
      rating: g.rating ?? 0, count: g.userRatingCount ?? 0, priceLevel: g.priceLevel, openNow: g.currentOpeningHours?.openNow,
      closed: g.businessStatus === "CLOSED_PERMANENTLY" || g.businessStatus === "CLOSED_TEMPORARILY", mapsUri: g.googleMapsUri,
      servesCoffee: g.servesCoffee, servesBreakfast: g.servesBreakfast, servesBrunch: g.servesBrunch, servesLunch: g.servesLunch,
      servesDinner: g.servesDinner, servesBeer: g.servesBeer, servesWine: g.servesWine, servesCocktails: g.servesCocktails,
      outdoorSeating: g.outdoorSeating,
    };
  } catch { return null; }
}

const nameKey = (s: string) => s.toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "");

const nice = (s: string) => s.replace(/[-_]/g, " ");

/** "People with your taste" needs at least this many of them. */
const MIN_PEERS = 3;

recsRouter.post("/recs/rank", requireAuth, async (req, res) => {
  const parsed = body.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Check the request." });
  const b = parsed.data;
  const userId = me(req).userId;
  const rejected = new Set(b.rejected);
  const candidates = b.candidates.filter((c) => !rejected.has(c.key));

  // 1. Tags, creating any we're missing or that predate looks and what-to-order (one Gemini call, at most 30 places).
  const all = [...candidates, ...b.loved, ...b.disliked];
  const have = new Map((await prisma.placeTag.findMany({ where: { key: { in: all.map((c) => c.key) } } })).map((t) => [t.key, t as Tag]));
  const missing = all.filter((c, i, a) => (!have.has(c.key) || have.get(c.key)!.version < TAG_VERSION) && a.findIndex((x) => x.key === c.key) === i).slice(0, 30);
  if (missing.length) {
    await tagMissing(missing, b.city);
    for (const t of await prisma.placeTag.findMany({ where: { key: { in: missing.map((c) => c.key) } } })) have.set(t.key, t as Tag);
  }

  // 3. What this person likes, from the places they loved and disliked plus what they told us.
  const loved = b.loved.map((c) => have.get(c.key)).filter((t): t is Tag => !!t);
  const disliked = b.disliked.map((c) => have.get(c.key)).filter((t): t is Tag => !!t);
  const avg = (xs: number[]) => xs.reduce((a, x) => a + x, 0) / xs.length;
  let target = loved.length ? avg(loved.map((t) => t.priceTier)) : b.prefs.budget === "treat" ? 3.2 : b.prefs.budget === "everyday" ? 1.8 : 2.5;
  target = Math.min(4, Math.max(1, target + 0.3 * b.notForMe.tooCasual - 0.3 * b.notForMe.pricey));
  const likedSettings = new Set(loved.map((t) => t.setting));
  const likedVibes = new Map<string, number>();
  for (const t of loved) for (const v of t.vibes) likedVibes.set(v, (likedVibes.get(v) ?? 0) + 1);
  const likedCuisines = new Set(loved.map((t) => t.cuisine.toLowerCase()).filter(Boolean));
  const dislikedCuisines = new Set([...disliked.map((t) => t.cuisine.toLowerCase()), ...b.notForMe.cuisines.map((c) => c.toLowerCase())].filter(Boolean));
  const likesLocalSpots = likedSettings.has("hawker") || loved.some((t) => t.crowd === "locals");
  // 7. Looks: how much good-looking, design-led places matter to this person.
  const lovedLooks = loved.length ? avg(loved.map((t) => t.aesthetic ?? 0)) : 1;
  const looksWeight = b.prefs.looks === "aesthetic" ? 1.2 : lovedLooks >= 1.8 ? 0.9 : 0.5;

  // 4. People like you: those who loved what you loved, and how many of them loved each candidate. Only people who
  // share their visits, never anyone blocked either way, and only once there are enough of them that no single
  // person's visits can be read off a pick.
  const peerBoost = new Map<string, number>();
  if (b.loved.length) {
    const blocked = await blockedIds(userId);
    const shared = await prisma.visitEntry.groupBy({
      by: ["userId"],
      where: {
        applePlaceId: { in: b.loved.map((c) => c.key) }, verdict: { gte: 4 },
        userId: { notIn: [userId, ...blocked] }, user: { shareVisits: true },
      },
      _count: true,
    });
    if (shared.length >= MIN_PEERS) {
      const weight = new Map(shared.map((s) => [s.userId, Math.log1p(s._count)]));
      const hits = await prisma.visitEntry.findMany({
        where: { userId: { in: [...weight.keys()] }, applePlaceId: { in: candidates.map((c) => c.key) }, verdict: { gte: 4 } },
        select: { userId: true, applePlaceId: true },
      });
      for (const h of hits) if (h.applePlaceId) peerBoost.set(h.applePlaceId, (peerBoost.get(h.applePlaceId) ?? 0) + (weight.get(h.userId) ?? 0));
    }
  }

  // Places you've been can come back (your favourites are fair game), but never anywhere you rated badly, and
  // "Not for me" covers every outlet of a place.
  const mine = await prisma.visitEntry.findMany({ where: { userId }, select: { customName: true, verdict: true } });
  const beenBrands = new Set(mine.map((v) => brandKey(v.customName ?? "")).filter(Boolean));
  const noBrands = new Set([
    ...mine.filter((v) => (v.verdict ?? 3) <= 2).map((v) => brandKey(v.customName ?? "")),
    ...b.disliked.map((c) => brandKey(c.name)), ...b.rejectedNames.map(brandKey),
  ].filter(Boolean));
  const lovedBrands = new Set([...mine.filter((v) => (v.verdict ?? 0) >= 4).map((v) => brandKey(v.customName ?? "")), ...b.loved.map((c) => brandKey(c.name))].filter(Boolean));
  const byHour = b.hour !== undefined && !["coffee", "bar", "restaurant"].includes(b.want);

  // 6. Talked about in this city's food press lately.
  const buzz = await buzzFor(b.city).catch(() => []);

  // 2 + 3. Gate and score.
  type Scored = { c: Cand; t?: Tag; score: number; reason: string; bz?: (typeof buzz)[number]; been: boolean };
  const scored: Scored[] = [];
  for (const c of candidates) {
    const brand = brandKey(c.name);
    if (noBrands.has(brand)) continue;
    if (byHour && !suitsHour(c.kind, b.hour!)) continue;
    const been = beenBrands.has(brand);
    const t = have.get(c.key);
    const bz = matchBuzz(c.name, buzz);
    let score = c.website ? 0.5 : 0;
    let reason = "";
    let personal = false;
    if (t) {
      if (t.setting === "kiosk" || t.setting === "food_court") continue;
      if (t.setting === "mall" && !likedSettings.has("mall")) score -= 3 + 2 * Math.min(2, b.notForMe.mall);
      if (t.chain && !loved.some((l) => l.chain)) score -= 4;
      if (t.setting === "hawker" && !likesLocalSpots) score -= b.prefs.newcomer ? 2 : 0.5;
      score -= Math.abs(t.priceTier - target) * 1.2;
      const vibeHits = t.vibes.filter((v) => likedVibes.has(v));
      score += Math.min(3, vibeHits.reduce((a, v) => a + Math.min(2, likedVibes.get(v)!), 0) * 0.7);
      const cz = t.cuisine.toLowerCase();
      if (likedCuisines.has(cz)) score += 1.5;
      if (dislikedCuisines.has(cz)) score -= 2.5;
      score += t.reputation * (b.prefs.style === "classics" ? 1.3 : b.prefs.style === "gems" ? 0.5 : 0.9);
      if (b.prefs.style === "gems" && t.vibes.includes("hidden-gem")) score += 1;
      if (b.prefs.newcomer) score += t.crowd === "locals" && !likesLocalSpots ? -0.5 : 0.5;
      score += (t.aesthetic ?? 0) * looksWeight;
      if (b.occasion && (t.bestFor ?? []).includes(b.occasion)) score += 1.5;
      if (b.occasion === "date" && t.vibes.includes("date-night")) score += 0.5;
      // The reason: the loved place it's most like, else what stands out.
      const twin = loved
        .filter((l) => brandKey(l.name) !== brand)
        .map((l) => ({ l, n: l.vibes.filter((v) => t.vibes.includes(v)).length + (l.setting === t.setting ? 1 : 0) + (l.cuisine === t.cuisine ? 1 : 0) }))
        .sort((a, b2) => b2.n - a.n)[0];
      const like = loved.find((l) => l.key === twin?.l.key);
      if (twin && twin.n >= 2 && like) {
        const shared = t.vibes.filter((v) => like.vibes.includes(v)).slice(0, 2).map(nice);
        reason = `Because you loved ${like.name}${shared.length ? `: same ${shared.join(", ")} feel` : ""}`;
        personal = true;
      } else if (t.aesthetic >= 2 && looksWeight >= 0.9) reason = t.blurb || "Easily one of the best-looking spots around";
      else if (t.reputation >= 2) reason = t.blurb || "Well regarded, and new to you";
      else if (vibeHits.length) reason = `Your kind of ${nice(vibeHits[0])} spot`;
      else reason = t.blurb;
    }
    if (bz) {
      score += Math.min(3, 1 + bz.score) * (b.prefs.style === "gems" ? 0.8 : 1) + (b.prefs.newcomer ? 0.5 : 0);
      if (bz.aesthetic) score += 0.5 * looksWeight;
      if (!personal) reason = buzzLine(bz);
    }
    const peers = peerBoost.get(c.key) ?? 0;
    if (peers > 0) { score += Math.min(3, 1.5 * peers); if (!personal) reason = "People with your taste loved it"; }
    // Somewhere you've been: favourites come back now and then, ahead of a so-so new place but behind a great one.
    if (been) {
      if (lovedBrands.has(brand)) { score += 0.5; reason = "An old favourite. Worth a return trip"; }
      else score -= 1.5;
    }
    scored.push({ c, t, score, reason, bz, been });
  }
  scored.sort((a, b2) => b2.score - a.score);
  // One outlet per brand: the best-scoring one.
  const seenBrand = new Set<string>();
  for (let i = 0; i < scored.length; i++) {
    const k = brandKey(scored[i].c.name);
    if (seenBrand.has(k)) { scored.splice(i, 1); i--; } else seenBrand.add(k);
  }

  // 5. Google's live facts on the front-runners: drop anything closed, not serving what this pick is for, or
  // rated poorly by enough people; nudge the rest by a rating weighed by how many gave it.
  type Out = {
    key: string; score: number; reason: string; been: boolean; rating?: number; ratingCount?: number; signature?: string;
    tags?: { setting: string; priceTier: number; vibes: string[]; aesthetic: number; bestFor: string[] };
    buzz?: { line: string; source: string; title: string; url: string; publishedAt: string };
    google?: { priceLevel?: string; openNow?: boolean; mapsUri?: string };
  };
  const checked: { s: Scored; g: GoogleFacts | null }[] = [];
  let lookups = 0;
  for (const s of scored.slice(0, 10)) {
    let g: GoogleFacts | null = null;
    if (lookups < 5 && checked.filter((x) => x.g).length < 4) {
      lookups++;
      g = await googleFacts(s.c);
      if (g) {
        if (g.closed) continue;
        if (!servesWhat(s.c.kind, b.want, g)) continue;
        if (b.openNow && g.openNow === false) continue;
        if (g.count >= 30 && trustedRating(g.rating, g.count) < 4.0) continue;
        if (g.rating > 0) s.score += (trustedRating(g.rating, g.count) - 4.3) * 3;
      }
    }
    checked.push({ s, g });
    if (checked.length === 7) break;
  }
  checked.sort((a, b2) => b2.s.score - a.s.score);
  const out: Out[] = checked.slice(0, 5).map(({ s, g }) => ({
    key: s.c.key, score: Math.round(s.score * 100) / 100, reason: s.reason, been: s.been,
    ...(g && g.rating > 0 ? { rating: g.rating, ratingCount: g.count } : {}),
    ...(s.t?.signature || s.bz?.signature ? { signature: s.t?.signature || s.bz?.signature } : {}),
    ...(s.t ? { tags: { setting: s.t.setting, priceTier: s.t.priceTier, vibes: s.t.vibes, aesthetic: s.t.aesthetic ?? 0, bestFor: s.t.bestFor ?? [] } } : {}),
    ...(s.bz ? { buzz: { line: buzzLine(s.bz), source: s.bz.top.source, title: s.bz.top.title, url: s.bz.top.url, publishedAt: s.bz.top.publishedAt.toISOString() } } : {}),
    ...(g ? { google: { priceLevel: g.priceLevel, openNow: g.openNow, mapsUri: g.mapsUri } } : {}),
  }));
  res.json({ picks: out });
});

/**
 * What a city's food press has been writing about lately, best first. The phone looks the names up on Apple Maps
 * (free) to show them and to add them to the candidates it sends to /recs/rank.
 */
recsRouter.get("/recs/buzz", requireAuth, async (req, res) => {
  const city = String(req.query.city ?? "").slice(0, 80);
  const kind = String(req.query.kind ?? "");
  const limit = Math.min(40, Math.max(1, Number(req.query.limit ?? 20) || 20));
  const covered = !!feedsFor(city, allFeeds());
  const places = (await buzzFor(city).catch(() => [])).filter((p) => !kind || p.kind === kind).slice(0, limit);
  res.json({
    city, covered,
    places: places.map((p) => ({
      name: p.name, area: p.area, kind: p.kind, why: p.why, signature: p.signature, aesthetic: p.aesthetic,
      articles: p.articles, sources: p.sources, line: buzzLine(p),
      top: { source: p.top.source, title: p.top.title, url: p.top.url, publishedAt: p.top.publishedAt.toISOString() },
    })),
  });
});

/** Which cities' feeds have been read, when, and which feeds failed. */
recsRouter.get("/recs/buzz/status", requireAuth, async (_req, res) => {
  const rows = await prisma.buzzCity.findMany({ orderBy: { city: "asc" } });
  const feeds = allFeeds();
  res.json({
    cities: Object.keys(feeds).map((city) => {
      const r = rows.find((x) => x.city === city);
      return { city, feeds: feeds[city].map((f) => f.name), refreshedAt: r?.refreshedAt ?? null, feedsOk: r?.feedsOk ?? 0, feedsFailed: r?.feedsFailed ?? [], articles: r?.articles ?? 0, mentions: r?.mentions ?? 0 };
    }),
  });
});

const wordBody = z.object({
  name: z.string().min(1).max(200),
  area: z.string().max(80).default(""),
  city: z.string().max(80).default(""),
  kind: z.string().max(20).default(""),
});

/**
 * "What people are saying": a live summary from Google Search (reviews, blogs, Reddit, Instagram and TikTok
 * mentions that Google can see), for the person who asked only, with Google's search suggestions to show
 * alongside it. Never cached or stored (Gemini grounding terms). Capped per person and per day.
 */
recsRouter.post("/recs/word", requireAuth, async (req, res) => {
  res.setHeader("Cache-Control", "private, no-store");
  const parsed = wordBody.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Check the request." });
  const w = parsed.data;
  const userId = me(req).userId;
  if (!env.geminiApiKey) return res.status(503).json({ error: "Not available right now." });
  if (!(await spend(`word:${userId}`, env.wordPerPersonDaily))) return res.status(429).json({ error: "That's today's lot. More tomorrow." });
  if (!(await spend("word", env.wordAiDailyCap))) return res.status(429).json({ error: "Busy today. Try again tomorrow." });
  const where = [w.area, w.city].filter(Boolean).join(", ");
  const kind = w.kind === "coffee" ? "café" : w.kind === "bar" ? "bar" : "restaurant";
  const prompt = `What are people saying about ${w.name}, the ${kind} in ${where || "this city"}? Look at recent Google reviews,
food blogs, Reddit and Instagram or TikTok posts that search can find. Answer in exactly these four lines and nothing else,
each under 18 words, plain and specific, no hype:
Loved for: ...
Order: ...
Heads-up: ...
Vibe: ...
If you can't find this exact venue, reply only: NOT FOUND`;
  const g = await geminiGrounded(prompt);
  if (!g) return res.status(502).json({ error: "Couldn't check right now." });
  const lines = wordLines(g.text);
  res.json({ ...lines, text: g.text, sources: g.sources.slice(0, 5), searchHtml: g.searchHtml, queries: g.queries });
});
