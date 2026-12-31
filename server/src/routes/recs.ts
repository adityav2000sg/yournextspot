import { NOT_REPORTED } from "../lib/moderation.js";
import { closedKeys } from "./visitsSocial.js";
import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { latestFirst, latestPer, latestPerSpot, newestFirst, saidSelect, stillLoved } from "../lib/friendStats.js";
import { sealedFor } from "../lib/sealed.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { buzzLine, matchBuzz, servesWhat, suitsHour, trustedRating, wordLines } from "../lib/buzz.js";
import { allFeeds, buzzFor } from "../lib/buzzJob.js";
import { geminiGrounded, geminiHealth, geminiJson, spend } from "../lib/gemini.js";
import { feedsFor } from "../lib/buzz.js";
import { PlaceIndex, brandKey, normName } from "../lib/placeMatch.js";
import { buildPlan, tripCities, type PlanInput } from "../lib/cityPlan.js";
import { hadDish, lovedDishes } from "../lib/lovedDishes.js";
import { cityFavourites, sharingFriends, visitPlace, visitSelect } from "./friendMatches.js";
import { instaLines } from "../lib/insta.js";
import {
  areaQueries, buildProfile, crowdLine, isChain, isProven, junkType, looksWeight, profileLine, qualityScore, ratingBand, surpriseOrder, tasteFit, twinOf, type Logged,
  type Tag,
} from "../lib/recsEngine.js";
import { blockedIds } from "../lib/social.js";
import { guideCities, guideFor, matchGuide, type GuideVote } from "../lib/guide.js";
import { langFrom } from "../lib/pushText.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { voteIn, votesIn } from "../lib/voteText.js";
import { picksIn } from "../lib/whyText.js";

/**
 * Smart picks for Recommend me and Surprise me. The phone sends nearby candidates (Apple Maps, free) and a summary
 * of the person's taste; we answer with the best few, best first, each with a reason. How we decide is in
 * lib/recsEngine.ts; this file gathers the facts:
 * - Tags: Gemini Flash-Lite describes every venue once (setting, price, vibe, cuisine, reputation, looks) and we
 *   keep those for everyone, including every place the person has logged, so their whole log shapes their profile.
 * - Quality: one or two Google Text Searches for the area ("best specialty coffee", "best Japanese restaurant",
 *   "aesthetic restaurant") give live ratings for up to 40 places at once; those are matched to the candidates.
 *   Live only, never stored (Places terms), capped per day. Plus the city's food press and people with your taste.
 * - Gate: kiosks, food courts, fast food and anything Google's crowd rates poorly never show; places with no
 *   evidence they're good only appear when nothing proven is nearby.
 * - Rerank: Gemini looks at the best eight against the person's profile and orders them with a one-line reason.
 * Also: GET /recs/buzz (what's being written about in a city) and POST /recs/word (a live "what people are saying",
 * grounded in Google Search, shown only to the person who asked and never stored).
 * Mounted under /native.
 */
export const recsRouter = Router();

/**
 * Q6: how a place sits with someone's dietary profile, as a score nudge. Bars step well back for "no-alcohol";
 * a cuisine or name that says vegetarian, vegan, halal, kosher or gluten-free steps forward for people who want it;
 * pork-forward places step back for "no-pork" and "halal". Nothing is hidden: the place page says why.
 */
export function dietFit(diet: string[], kind: string, cuisine: string, name: string): number {
  const text = `${cuisine} ${name}`.toLowerCase();
  let d = 0;
  if (diet.includes("no-alcohol") && kind === "bar") d -= 3;
  if ((diet.includes("vegan")) && /\bvegan|plant/.test(text)) d += 1.2;
  if ((diet.includes("vegetarian") || diet.includes("vegan")) && /vegetarian|\bveg\b|vegan|plant|salad|falafel/.test(text)) d += 0.8;
  if ((diet.includes("vegetarian") || diet.includes("vegan")) && /steak|bbq|barbecue|grill|burger|yakiniku|churrasc|smokehouse|butcher/.test(text)) d -= 1;
  if (diet.includes("halal") && /halal|muslim|malay|turkish|lebanese|middle eastern|arab|persian|pakistani/.test(text)) d += 1;
  if ((diet.includes("halal") || diet.includes("no-pork")) && /pork|bak kut teh|char siu|siu yuk|tonkatsu|lechon|bacon|iberico|charcuterie/.test(text)) d -= 2;
  if (diet.includes("kosher") && /kosher|jewish/.test(text)) d += 1;
  if (diet.includes("gluten-free") && /gluten|celiac|coeliac/.test(text)) d += 0.8;
  return d;
}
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
  // Where the person is and how far they'll go, for the area search (newer apps; older ones get the candidates' middle).
  here: z.object({ lat: z.number(), lng: z.number(), radius: z.number().min(100).max(40_000).default(1500) }).optional(),
  // Newer apps can show places that weren't among their candidates (found by the area search): key "g:<Google id>".
  includeFound: z.boolean().default(false),
  // Names /recs/instagram gave this person moments ago (food creators on Instagram are posting about them). The phone
  // shows Google's search chip with any pick they vouch for; nothing of it is kept on either side.
  instagram: z.array(z.string().min(1).max(120)).max(20).default([]),
  // Newer apps: only picks with a vote behind them, or none at all (the app then says so), never a gamble.
  strict: z.boolean().default(false),
  // Surprise me: somewhere new to you (never one you've logged), and any of the best few can win.
  surprise: z.boolean().default(false),
});

const TAG_VERSION = 2;
/** How long a pick stays "already shown" for that person. */
const SHOWN_FOR_MS = 3 * 86_400_000;
const BEST_FOR = ["date", "friends", "solo", "work", "family", "group", "quick"];

const SETTINGS = ["hawker", "food_court", "mall", "standalone", "hotel", "destination", "kiosk"];
const VIBES = ["aesthetic", "design-led", "cosy", "date-night", "lively", "casual", "upscale", "hidden-gem", "institution", "family", "work-friendly", "view", "outdoor", "late-night", "quick-bite"];

/** Tags the places we haven't seen yet (or tagged before looks and what-to-order existed), in one Gemini call. */
async function tagMissing(places: Cand[], city: string, timeoutMs = 20_000): Promise<void> {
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
  const rows = (await geminiJson<Partial<Tag>[]>(prompt, schema, { timeoutMs, label: "recs-tag" })) ?? [];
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
async function googleFacts(userId: string, p: Cand, timeoutMs = 6000): Promise<GoogleFacts | null> {
  if (!(await googleAllowed(userId))) return null;
  try {
    const r = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": GOOGLE_FIELDS },
      body: JSON.stringify({ textQuery: p.name, maxResultCount: 1, locationBias: { circle: { center: { latitude: p.lat, longitude: p.lng }, radius: 150 } } }),
      signal: AbortSignal.timeout(timeoutMs),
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

const nameKey = (s: string) => s.toLowerCase().normalize("NFKD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9]+/g, "");

const nice = (s: string) => s.replace(/[-_]/g, " ");

/** "People with your taste" needs at least this many of them. */
export const MIN_PEERS = 3;

/** One place from an area search: Google's live facts, shown with Google's name and never stored. */
export type Area = {
  id: string; name: string; lat: number; lng: number; rating: number; count: number; priceLevel?: string; primaryType?: string;
  mapsUri?: string; closed: boolean; openNow?: boolean;
};
const AREA_FIELDS = ["id", "displayName", "location", "rating", "userRatingCount", "priceLevel", "primaryType", "googleMapsUri",
  "businessStatus", "currentOpeningHours.openNow"].map((f) => `places.${f}`).join(",");

/** The same person asking again within minutes (another pick, "Not for me") reuses the answer. Memory only, per person. */
/**
 * One Google rating lookup, if today's allowance has room: the person's own share first (so a few heavy users can't
 * leave everyone else's picks without ratings), then the whole server's daily cap.
 */
let capLoggedFor = "";
async function googleAllowed(userId: string): Promise<boolean> {
  if (!env.googlePlacesKey) return false;
  if (!(await spend(`google-rating:${userId}`, env.googleRatingsPerUser))) return false;
  if (await spend("google-rating", env.googleRatingsDailyCap)) return true;
  const day = new Date().toISOString().slice(0, 10);
  if (capLoggedFor !== day) { capLoggedFor = day; console.warn(`recs: Google rating cap (${env.googleRatingsDailyCap}) used up for ${day}`); }
  return false;
}

const areaSession = new Map<string, { at: number; rows: Area[] }>();
const SESSION_MS = 10 * 60_000;

/**
 * Up to 20 well-rated places in a rectangle around the person for one query ("best specialty coffee"), with their
 * ratings: one billed Text Search for twenty ratings, where checking places one by one costs one each.
 */
export async function googleArea(userId: string, q: { text: string; type?: string }, at: { lat: number; lng: number }, radius: number, openNow: boolean, timeoutMs: number): Promise<Area[] | null> {
  const sk = `${userId}|${q.text}|${q.type ?? ""}|${at.lat.toFixed(3)},${at.lng.toFixed(3)}|${Math.round(radius / 500)}|${openNow}`;
  const hit = areaSession.get(sk);
  if (hit && Date.now() - hit.at < SESSION_MS) return hit.rows;
  if (!(await googleAllowed(userId))) return null;
  const dLat = radius / 111_320, dLng = radius / (111_320 * Math.max(0.2, Math.cos((at.lat * Math.PI) / 180)));
  try {
    const r = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": AREA_FIELDS },
      body: JSON.stringify({
        textQuery: q.text, ...(q.type ? { includedType: q.type } : {}), pageSize: 20, rankPreference: "RELEVANCE", minRating: 4,
        ...(openNow ? { openNow: true } : {}),
        locationRestriction: { rectangle: { low: { latitude: at.lat - dLat, longitude: at.lng - dLng }, high: { latitude: at.lat + dLat, longitude: at.lng + dLng } } },
      }),
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!r.ok) { console.warn(`recs area search: ${r.status}`); return null; }
    const d = (await r.json()) as { places?: {
      id?: string; displayName?: { text?: string }; location?: { latitude?: number; longitude?: number }; rating?: number; userRatingCount?: number;
      priceLevel?: string; primaryType?: string; googleMapsUri?: string; businessStatus?: string; currentOpeningHours?: { openNow?: boolean };
    }[] };
    const rows: Area[] = (d.places ?? []).filter((g) => g.id && g.displayName?.text && g.location?.latitude != null).map((g) => ({
      id: g.id!, name: g.displayName!.text!, lat: g.location!.latitude!, lng: g.location!.longitude ?? 0, rating: g.rating ?? 0,
      count: g.userRatingCount ?? 0, priceLevel: g.priceLevel, primaryType: g.primaryType, mapsUri: g.googleMapsUri,
      closed: g.businessStatus === "CLOSED_PERMANENTLY" || g.businessStatus === "CLOSED_TEMPORARILY", openNow: g.currentOpeningHours?.openNow,
    }));
    if (areaSession.size > 500) for (const [k, v] of areaSession) if (Date.now() - v.at > SESSION_MS) areaSession.delete(k);
    areaSession.set(sk, { at: Date.now(), rows });
    return rows;
  } catch { return null; }
}

function metres(a: { lat: number; lng: number }, b: { lat: number; lng: number }) {
  const r = Math.PI / 180, dLat = (b.lat - a.lat) * r, dLng = (b.lng - a.lng) * r;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dLng / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

/** The same venue on Apple Maps and Google: near each other and the same name, give or take a branch suffix. */
function sameVenue(c: { name: string; lat: number; lng: number }, g: Area): boolean {
  if (metres(c, g) > 250) return false;
  const a = nameKey(c.name), b = nameKey(g.name);
  if (a && b && (a === b || a.startsWith(b) || b.startsWith(a))) return true;
  const x = brandKey(c.name), y = brandKey(g.name);
  return !!x && x === y;
}

const kindOf = (want: string, type?: string) =>
  want === "coffee" || type === "cafe" ? "coffee" : want === "bar" || type === "bar" ? "bar" : "restaurant";

// One person can't spend everyone's daily Google and Gemini allowance: 120 picks a day is far past real use.
const rankTries = slidingWindow(120, 24 * 3_600_000, "recs.rankTries");

recsRouter.post("/recs/rank", requireAuth, async (req, res) => {
  const t0 = Date.now();
  if (!rankTries.take(me(req).userId)) return res.status(429).json({ error: "That's a lot of picks for one day. More tomorrow." });
  // The phone waits 20 s (12 s on older builds); answer well inside that.
  const left = () => 11_000 - (Date.now() - t0);
  const parsed = body.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Check the request." });
  const b = parsed.data;
  const userId = me(req).userId;
  const rejected = new Set(b.rejected);
  const candidates = b.candidates.filter((c) => !rejected.has(c.key));

  // Everything this person has logged, strongest opinions first: their whole log shapes the profile, not a top eight.
  const mine = await prisma.visitEntry.findMany({
    where: { userId }, orderBy: latestFirst, take: 500,
    select: { ...saidSelect, applePlaceId: true, customName: true, customCuisine: true, customArea: true, verdict: true, lat: true, lng: true },
  });
  const loggedCands = new Map<string, { c: Cand; verdict: number | null }>();
  for (const v of newestFirst(mine)) {
    if (!v.applePlaceId || !v.customName) continue;
    // Latest first: what you said last is what you think. An older verdict only fills in for a visit without one.
    const prev = loggedCands.get(v.applePlaceId);
    if (prev && (prev.verdict !== null || v.verdict === null)) continue;
    loggedCands.set(v.applePlaceId, {
      verdict: v.verdict,
      c: { key: v.applePlaceId, name: v.customName, lat: v.lat ?? 0, lng: v.lng ?? 0, kind: v.customCategory ?? "", cuisine: v.customCuisine ?? "", area: v.customArea ?? "", website: false },
    });
  }
  for (const c of b.loved) if (!loggedCands.has(c.key)) loggedCands.set(c.key, { c, verdict: 4 });
  for (const c of b.disliked) if (!loggedCands.has(c.key)) loggedCands.set(c.key, { c, verdict: 2 });

  // Where to look: where the person is, or the middle of their candidates.
  const mid = b.here ?? (() => {
    const lat = candidates.reduce((a, c) => a + c.lat, 0) / Math.max(1, candidates.length);
    const lng = candidates.reduce((a, c) => a + c.lng, 0) / Math.max(1, candidates.length);
    const far = Math.max(0, ...candidates.map((c) => metres({ lat, lng }, c)));
    return { lat, lng, radius: Math.min(8000, Math.max(800, far)) };
  })();

  // Tags we already have, for candidates and logged places alike.
  const allKeys = [...new Set([...candidates.map((c) => c.key), ...loggedCands.keys()])];
  const have = new Map((await prisma.placeTag.findMany({ where: { key: { in: allKeys } } })).map((t) => [t.key, t as Tag]));
  const stale = (k: string) => !have.has(k) || have.get(k)!.version < TAG_VERSION;

  // A first read of the profile, to shape the area search (best Japanese, aesthetic cafés...).
  const profileNow = () => buildProfile(
    [...loggedCands.values()].flatMap(({ c, verdict }) => (have.has(c.key) ? [{ tag: have.get(c.key)!, verdict } as Logged] : [])),
    b.prefs,
  );
  const draft = profileNow();
  // One area search per ask: twenty rated places for one call. The free allowance is about 30 a day for everyone, so
  // a second search (and one-by-one lookups) would leave most asks with no ratings at all.
  const queries = areaQueries(b.want, "", draft, b.hour).slice(0, 1);

  // Google's live ratings for the area (two searches at most), at the same time as tagging new places.
  const areaJob = Promise.all(queries.map((q) => googleArea(userId, q, mid, mid.radius, b.openNow, 3500)));
  const toTag = [
    ...candidates.filter((c) => stale(c.key)).slice(0, 24),
    // Eight more of the person's own logged places each time, strongest opinions first, until all are known.
    ...[...loggedCands.values()].filter(({ c }) => stale(c.key) && c.lat !== 0)
      .sort((x, y) => Math.abs((y.verdict ?? 3) - 3) - Math.abs((x.verdict ?? 3) - 3)).slice(0, 8).map((x) => x.c),
  ];
  const tagJob = toTag.length ? tagMissing(toTag, b.city, Math.max(3000, left() - 3500)).catch(() => undefined) : Promise.resolve();
  const [areas] = await Promise.all([areaJob, tagJob]);
  if (toTag.length) for (const t of await prisma.placeTag.findMany({ where: { key: { in: toTag.map((c) => c.key) } } })) have.set(t.key, t as Tag);
  const area = areas.flatMap((a) => a ?? []).filter((g, i, all) => all.findIndex((x) => x.id === g.id) === i);

  // Places the area search found that the phone didn't send: newer apps can show them too.
  const found: Cand[] = [];
  if (b.includeFound) {
    for (const g of area) {
      if (candidates.some((c) => sameVenue(c, g)) || rejected.has(`g:${g.id}`)) continue;
      if (metres(mid, g) > mid.radius * 1.1) continue;
      found.push({ key: `g:${g.id}`, name: g.name, lat: g.lat, lng: g.lng, kind: kindOf(b.want, g.primaryType), cuisine: "", area: "", website: false });
    }
    const untagged = found.filter((c) => stale(c.key)).slice(0, 12);
    if (untagged.length && left() > 5000) {
      await tagMissing(untagged, b.city, Math.min(4000, left() - 4000)).catch(() => undefined);
      for (const t of await prisma.placeTag.findMany({ where: { key: { in: untagged.map((c) => c.key) } } })) have.set(t.key, t as Tag);
    }
  }
  const pool = [...candidates, ...found.slice(0, 20)];
  const areaFor = new Map<string, Area>();
  for (const c of pool) {
    const g = c.key.startsWith("g:") ? area.find((a) => `g:${a.id}` === c.key) : area.find((a) => sameVenue(c, a));
    if (g) areaFor.set(c.key, g);
  }

  // What this person likes, from every logged place we know the shape of, plus what they've told us.
  const profile = profileNow();
  profile.price = Math.min(4, Math.max(1, profile.price + 0.3 * b.notForMe.tooCasual - 0.3 * b.notForMe.pricey));
  const lw = looksWeight(profile, b.prefs.looks);
  const dislikedCuisines = new Set(b.notForMe.cuisines.map((c) => c.toLowerCase()));

  // People like you: those who loved what you loved, and how many of them loved each candidate. Only people who
  // share their visits, never anyone blocked either way, and only once there are enough of them that no single
  // person's visits can be read off a pick.
  const lovedKeys = [...loggedCands.values()].filter((x) => (x.verdict ?? 0) >= 4).map((x) => x.c.key).slice(0, 60);
  const peerBoost = new Map<string, number>();
  if (lovedKeys.length) {
    const blocked = await blockedIds(userId);
    const shared = await prisma.visitEntry.groupBy({
      by: ["userId"],
      where: { applePlaceId: { in: lovedKeys }, verdict: { gte: 4 }, justMe: false, userId: { notIn: [userId, ...blocked] }, user: { shareVisits: true } },
      _count: true,
    });
    if (shared.length >= MIN_PEERS) {
      const weight = new Map(shared.map((s) => [s.userId, Math.log1p(s._count)]));
      const hits = await prisma.visitEntry.findMany({
        where: { userId: { in: [...weight.keys()] }, applePlaceId: { in: candidates.map((c) => c.key) }, verdict: { gte: 4 }, justMe: false },
        select: { userId: true, applePlaceId: true },
      });
      for (const h of hits) if (h.applePlaceId) peerBoost.set(h.applePlaceId, (peerBoost.get(h.applePlaceId) ?? 0) + (weight.get(h.userId) ?? 0));
    }
  }

  // Friends who loved a candidate: the strongest vote there is. Only friends who share their visits, never anyone
  // blocked either way.
  const friendVotes = new Map<string, string[]>();
  {
    const blocked = await blockedIds(userId);
    const rows = await prisma.friendship.findMany({
      where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
      select: { requesterId: true, addresseeId: true, requester: { select: { displayName: true, shareVisits: true } }, addressee: { select: { displayName: true, shareVisits: true } } },
    });
    const friends = new Map<string, string>();
    for (const r of rows) {
      const [id, u] = r.requesterId === userId ? [r.addresseeId, r.addressee] : [r.requesterId, r.requester];
      if (u.shareVisits && !blocked.has(id)) friends.set(id, (u.displayName ?? "").trim().split(/\s+/)[0] || "A friend");
    }
    if (friends.size) {
      const hits = await prisma.visitEntry.findMany({
        where: { userId: { in: [...friends.keys()] }, applePlaceId: { in: candidates.map((c) => c.key) }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId) },
        select: { ...saidSelect, userId: true, applePlaceId: true, customName: true, city: true, customArea: true, verdict: true }, orderBy: latestFirst,
      });
      for (const h of stillLoved(hits)) {
        if (!h.applePlaceId) continue;
        const names = friendVotes.get(h.applePlaceId) ?? [];
        const n = friends.get(h.userId)!;
        if (!names.includes(n)) friendVotes.set(h.applePlaceId, [...names, n]);
      }
    }
  }

  // Loved on Chili: at least three people (who share their visits, never anyone blocked) rated it 4 or 5. Counts only.
  const chiliLoved = new Map<string, number>();
  {
    const blocked = await blockedIds(userId);
    const rows = await prisma.visitEntry.groupBy({
      by: ["applePlaceId", "userId"],
      where: { applePlaceId: { in: pool.map((c) => c.key).filter((k) => !k.startsWith("g:")) }, verdict: { gte: 4 }, justMe: false, userId: { notIn: [userId, ...blocked] }, user: { shareVisits: true } },
    });
    for (const r of rows) if (r.applePlaceId) chiliLoved.set(r.applePlaceId, (chiliLoved.get(r.applePlaceId) ?? 0) + 1);
  }

  // Places you've been can come back (your favourites are fair game), but never anywhere you rated badly, and
  // "Not for me" covers every outlet of a place.
  const beenBrands = new Set(mine.map((v) => brandKey(v.customName ?? "")).filter(Boolean));
  const mineNow = latestPer(mine.filter((v) => v.verdict !== null && v.customName), (v) => brandKey(v.customName ?? ""));
  const noBrands = new Set([
    ...mineNow.filter((v) => (v.verdict ?? 3) <= 2).map((v) => brandKey(v.customName ?? "")),
    ...b.disliked.map((c) => brandKey(c.name)), ...b.rejectedNames.map(brandKey),
  ].filter(Boolean));
  const lovedBrands = new Set([...mineNow.filter((v) => (v.verdict ?? 0) >= 4).map((v) => brandKey(v.customName ?? "")), ...b.loved.map((c) => brandKey(c.name))].filter(Boolean));
  const byHour = b.hour !== undefined && !["coffee", "bar", "restaurant"].includes(b.want);

  // Talked about in this city's food press lately.
  const buzz = await buzzFor(b.city).catch(() => []);

  // Who vouches for a pick, shown with it: your own favourite, a friend, a guide, the press, or people with your taste.
  type Vouch = { kind: "favourite" | "friend" | "guide" | "chili" | "instagram" | "press" | "people" | "crowd"; line: string; source?: string; url?: string };
  const insta = b.instagram.map((name) => ({ name, nameKey: normName(name) })).filter((x) => x.nameKey);
  type Scored = {
    c: Cand; t?: Tag; g?: Area; score: number; reason: string; personal: boolean; proven: boolean; bz?: (typeof buzz)[number]; been: boolean;
    gv?: GuideVote; vouch?: Vouch;
  };
  let scored: Scored[] = [];
  for (const c of pool) {
    const brand = brandKey(c.name);
    if (noBrands.has(brand)) continue;
    const been = beenBrands.has(brand);
    // Surprise is somewhere new: never a place you've logged.
    if (b.surprise && been) continue;
    const fv = friendVotes.get(c.key);
    // A chain only shows when a friend or you loved that one.
    if (isChain(brand) && !fv && !lovedBrands.has(brand)) continue;
    if (byHour && !suitsHour(c.kind, b.hour!)) continue;
    const t = have.get(c.key);
    const g = areaFor.get(c.key);
    // The gate: never a kiosk, food court, fast food or anything closed or poorly rated by enough people.
    if (t && (t.setting === "kiosk" || t.setting === "food_court")) continue;
    if (g && (g.closed || junkType(g.primaryType) || (b.openNow && g.openNow === false))) continue;
    const band = ratingBand(g?.rating, g?.count);
    if (band === "bad") continue;
    const bz = matchBuzz(c.name, buzz);
    const peers = peerBoost.get(c.key) ?? 0;
    const gv = matchGuide(c.name, c.kind, b.city);
    const loved = chiliLoved.get(c.key) ?? 0;
    const iv = insta.length ? matchBuzz(c.name, insta) : undefined;

    let score = qualityScore({ rating: g?.rating, count: g?.count, reputation: t?.reputation, buzz: bz ? 1 + bz.score : 0, peers });
    if (c.website) score += 0.3;
    // Where locals go counts nearly as much as an award, so the two take turns at the top.
    if (gv) score += gv.everyday ? Math.max(2.5, gv.weight) : gv.weight;
    if (fv) score += 2 + 0.5 * Math.min(2, fv.length - 1);
    if (loved >= MIN_PEERS) score += 1 + 0.25 * Math.min(4, loved - MIN_PEERS);
    if (iv) score += 1.5;
    let reason = "", personal = false;
    if (t) {
      score += tasteFit(t, profile);
      score += (t.aesthetic ?? 0) * lw;
      if (t.setting === "mall" && !profile.mallOk) score -= 3 + 2 * Math.min(2, b.notForMe.mall);
      if (t.chain && !profile.chainOk) score -= 5;
      if (t.setting === "hawker" && !profile.localOk) score -= b.prefs.newcomer ? 2.5 : 1.5;
      if (b.notForMe.tooCasual && t.vibes.some((v) => v === "casual" || v === "quick-bite")) score -= 0.8 * Math.min(3, b.notForMe.tooCasual);
      if (b.notForMe.pricey && t.priceTier >= 3) score -= 0.8 * Math.min(3, b.notForMe.pricey);
      if (dislikedCuisines.has(t.cuisine.toLowerCase())) score -= 3;
      if (b.prefs.style === "classics") score += t.reputation * 0.4;
      if (b.prefs.style === "gems") { if (t.vibes.includes("hidden-gem")) score += 1; if (t.chain || t.reputation >= 3) score -= 0.5; }
      if (b.prefs.newcomer) score += t.crowd === "locals" && !profile.localOk ? -0.5 : 0.3;
      if (b.occasion && (t.bestFor ?? []).includes(b.occasion)) score += 1.5;
      if (b.occasion === "date" && t.vibes.includes("date-night")) score += 0.5;
      const twin = twinOf(t, profile);
      if (twin) { reason = `Because you loved ${twin.name}${twin.shared.length ? `: same ${twin.shared.join(", ")} feel` : ""}`; personal = true; }
      else if (t.aesthetic >= 2 && lw >= 0.9) reason = t.blurb || "Easily one of the best-looking spots around";
      else if (t.reputation >= 2) reason = t.blurb || "Well regarded, and new to you";
      else reason = t.blurb;
    }
    if (bz) {
      if (bz.aesthetic) score += 0.5 * lw;
      if (b.prefs.newcomer) score += 0.5;
      if (!personal) reason = buzzLine(bz);
    }
    if (peers > 0 && !personal) reason = "People with your taste loved it";
    if (!reason && (band === "great" || band === "good") && g) reason = `${g.rating.toFixed(1)} on Google from ${g.count.toLocaleString("en")} people`;
    // Somewhere you've been: favourites come back now and then, ahead of a so-so new place but behind a great one.
    if (been) {
      if (lovedBrands.has(brand)) { score += 0.5; reason = "An old favourite. Worth a return trip"; personal = true; }
      else score -= 1.5;
    }
    // The vote behind it, strongest first, and that's what the pick says.
    let vouch: Vouch | undefined;
    if (been && lovedBrands.has(brand)) vouch = { kind: "favourite", line: reason };
    else if (fv) vouch = { kind: "friend", line: fv.length === 1 ? `${fv[0]} loved it` : `${fv[0]} and ${fv.length - 1} more friend${fv.length > 2 ? "s" : ""} loved it` };
    else if (gv) vouch = { kind: "guide", line: gv.line, source: gv.source, ...(gv.url ? { url: gv.url } : {}) };
    else if (loved >= MIN_PEERS) vouch = { kind: "chili", line: `Loved by ${loved} people on Chili` };
    else if (iv) vouch = { kind: "instagram", line: "Food creators are posting about it on Instagram", source: "Instagram, via Google Search" };
    else if (bz) vouch = { kind: "press", line: buzzLine(bz), source: bz.top.source, url: bz.top.url };
    else if (peers > 0) vouch = { kind: "people", line: "People with your taste loved it" };
    else if (g && crowdLine(g.rating, g.count)) vouch = { kind: "crowd", line: crowdLine(g.rating, g.count)!, source: "Google Maps" };
    if (vouch) { reason = vouch.line; personal = personal || vouch.kind === "favourite" || vouch.kind === "friend"; }
    const proven = isProven({ band, reputation: t?.reputation, aesthetic: t?.aesthetic, buzz: !!bz, peers }) || (been && lovedBrands.has(brand)) || !!vouch;
    scored.push({ c, t, g, score, reason, personal, proven, bz, been, gv, vouch });
  }
  // Nothing unproven while there are proven places to choose from; when there aren't, unproven ones go last.
  if (scored.filter((s) => s.proven).length >= 3) scored = scored.filter((s) => s.proven);
  else for (const s of scored) if (!s.proven) s.score -= 2.5;
  scored.sort((a, b2) => b2.score - a.score);
  // One outlet per brand: the best-scoring one.
  const seenBrand = new Set<string>();
  scored = scored.filter((s) => { const k = brandKey(s.c.name); if (seenBrand.has(k)) return false; seenBrand.add(k); return true; });

  // Q8: places two people say have closed for good never come up. Q6: the person's dietary profile.
  const closed = await closedKeys(scored.map((s) => s.c.key));
  if (closed.size) scored = scored.filter((s) => !closed.has(s.c.key));
  const diet = (await prisma.user.findUnique({ where: { id: userId }, select: { dietary: true } }))?.dietary ?? [];
  if (diet.length) {
    for (const s of scored) s.score += dietFit(diet, s.c.kind, s.c.cuisine, s.c.name);
    scored.sort((a, b2) => b2.score - a.score);
  }

  // Not the same place pick after pick: anything put in front of this person in the last three days (any outlet of it)
  // steps aside while there are at least two others to choose from.
  const shown = await prisma.recShown.findMany({ where: { userId, shownAt: { gte: new Date(Date.now() - SHOWN_FOR_MS) } }, select: { key: true, brand: true }, orderBy: { shownAt: "asc" } });
  const shownKeys = new Set(shown.map((r) => r.key)), shownBrands = new Set(shown.map((r) => r.brand).filter(Boolean));
  const isShown = (x: Scored) => shownKeys.has(x.c.key) || shownBrands.has(brandKey(x.c.name));
  // And a vote behind every pick: while anything vouched for is left that you haven't just been shown, only those.
  // Surprise me keeps every vouched place in reserve (shown ones last), so "again" never runs dry after one pick.
  const vouchedReserve = scored.filter((x) => x.vouch);
  const fresh = scored.filter((x) => !isShown(x));
  const freshVouched = fresh.filter((x) => x.vouch);
  if (freshVouched.length) scored = freshVouched;
  else if (fresh.length >= 2) scored = fresh;
  else for (const x of scored) if (isShown(x)) x.score -= 5;
  scored.sort((a, b2) => b2.score - a.score);

  // Front-runners the area search didn't cover: check up to two on Google one by one, if there's time and allowance.
  const facts = new Map<string, GoogleFacts>();
  let lookups = 0;
  for (const s of scored.slice(0, 6)) {
    if (s.g || s.c.key.startsWith("g:") || lookups >= 1 || left() < 5000) continue;
    lookups++;
    const g = await googleFacts(userId, s.c, 2500);
    if (!g) continue;
    facts.set(s.c.key, g);
    const band = ratingBand(g.rating, g.count);
    if (g.closed || band === "bad" || !servesWhat(s.c.kind, b.want, g) || (b.openNow && g.openNow === false)) { s.score = -Infinity; continue; }
    s.score += qualityScore({ rating: g.rating, count: g.count });
    if (band === "great" || band === "good") s.proven = true;
    const crowd = crowdLine(g.rating, g.count);
    if (crowd && !s.vouch) { s.vouch = { kind: "crowd", line: crowd, source: "Google Maps" }; s.reason = crowd; }
  }
  scored = scored.filter((s) => s.score > -Infinity).sort((a, b2) => b2.score - a.score);
  // Newer apps: a vote behind every pick, or nothing. An empty answer means "nothing vouched for here", and the
  // app says so (with the nearest vouched place) instead of guessing.
  if (b.strict || b.surprise) scored = scored.filter((s) => s.vouch);
  // Nothing vouched left that you haven't just seen: Surprise goes back to the vouched places you saw longest ago,
  // and only says "no more" when there's truly nothing with a vote behind it near you.
  if (b.surprise && scored.length === 0 && vouchedReserve.length) {
    const seenAt = new Map(shown.map((r, i) => [r.key, i]));
    scored = vouchedReserve.filter((x) => x.score > -Infinity).sort((x, y) => (seenAt.get(x.c.key) ?? -1) - (seenAt.get(y.c.key) ?? -1) || y.score - x.score);
  }

  // The last word: Gemini weighs the best eight against this person's profile, the way a friend who knows them would.
  const top = scored.slice(0, 8);
  const byAI = new Set<string>();
  if (top.length >= 3 && left() > 3500 && env.geminiApiKey && (await spend("recs-rerank", env.recsRerankDailyCap))) {
    const lines = top.map((s) => {
      const g = s.g ?? facts.get(s.c.key);
      return `key=${s.c.key} | ${s.c.name} | ${s.c.kind}${s.t ? ` | ${s.t.cuisine} | ${s.t.setting} | price ${s.t.priceTier}/4 | ${s.t.vibes.join("/")} | looks ${s.t.aesthetic}/3 | ${s.t.blurb}` : ""}`
        + `${g?.rating ? ` | Google ${g.rating} (${g.count})` : ""}${s.bz ? ` | in the press: ${buzzLine(s.bz)}` : ""}`;
    }).join("\n");
    const prompt = `You're a friend with great taste choosing where this person should go next${b.want ? ` (${b.want})` : ""}${b.occasion ? ` for ${b.occasion}` : ""} in ${b.city || "their city"}.
About them:
${profileLine(profile)}
Options:
${lines}
Score every option 0-10 for how much THEY would love it: similar to places they love, genuinely good (not tourist traps, chains or
mall food unless they go for that), and good-looking if they care about looks. Give a reason of max 12 words, specific to them
(name a place they love when it's apt), plain, no hype, no emoji.`;
    const schema = { type: "ARRAY", items: { type: "OBJECT", properties: { key: { type: "STRING" }, fit: { type: "INTEGER" }, reason: { type: "STRING" } }, required: ["key", "fit", "reason"] } };
    const judged = await geminiJson<{ key: string; fit: number; reason: string }[]>(prompt, schema, { timeoutMs: Math.min(5000, left() - 500), maxTokens: 2000, label: "recs-rerank" });
    for (const j of judged ?? []) {
      const s = top.find((x) => x.c.key === j.key);
      if (!s) continue;
      const fit = Math.min(10, Math.max(0, Math.round(j.fit ?? 5)));
      s.score += (fit - 5) * 0.9;
      if (!s.personal && !s.bz && !s.vouch && j.reason && fit >= 6) { s.reason = j.reason.slice(0, 100); byAI.add(s.c.key); }
    }
    top.sort((a, b2) => b2.score - a.score);
    scored = [...top, ...scored.slice(8)];
  }

  // Near-equals take turns: any of the best three within a whisker of the top can lead, so two picks in a row differ.
  // Surprise: mostly somewhere no friend has rated, now and then a friend's favourite, and any of the best few can win.
  if (b.surprise) scored = surpriseOrder(scored, (x) => friendVotes.has(x.c.key), Math.random());
  const lane = b.surprise && scored.length ? friendVotes.has(scored[0].c.key) : false;
  const close = b.surprise ? scored.filter((x) => friendVotes.has(x.c.key) === lane).slice(0, 8) : scored.slice(0, 3).filter((x) => x.score >= scored[0].score - 0.75);
  if (close.length > 1) {
    const lead = close[Math.floor(Math.random() * close.length)];
    scored = [lead, ...scored.filter((x) => x !== lead)];
  }

  type Out = {
    key: string; score: number; reason: string; been: boolean; rating?: number; ratingCount?: number; signature?: string;
    tags?: { setting: string; priceTier: number; vibes: string[]; aesthetic: number; bestFor: string[] };
    buzz?: { line: string; source: string; title: string; url: string; publishedAt: string };
    google?: { priceLevel?: string; openNow?: boolean; mapsUri?: string };
    place?: { name: string; lat: number; lng: number; kind: string };
    vouch?: Vouch;
  };
  const out: Out[] = scored.slice(0, 6).map((s) => {
    const g = s.g ?? facts.get(s.c.key);
    return {
      key: s.c.key, score: Math.round(s.score * 100) / 100, reason: s.reason, been: s.been,
      ...(g && g.rating > 0 ? { rating: g.rating, ratingCount: g.count } : {}),
      ...(s.t?.signature || s.bz?.signature ? { signature: s.t?.signature || s.bz?.signature } : {}),
      ...(s.t ? { tags: { setting: s.t.setting, priceTier: s.t.priceTier, vibes: s.t.vibes, aesthetic: s.t.aesthetic ?? 0, bestFor: s.t.bestFor ?? [] } } : {}),
      ...(s.bz ? { buzz: { line: buzzLine(s.bz), source: s.bz.top.source, title: s.bz.top.title, url: s.bz.top.url, publishedAt: s.bz.top.publishedAt.toISOString() } } : {}),
      ...(g ? { google: { priceLevel: g.priceLevel, openNow: g.openNow, mapsUri: "mapsUri" in g ? g.mapsUri : undefined } } : {}),
      ...(s.c.key.startsWith("g:") ? { place: { name: s.c.name, lat: s.c.lat, lng: s.c.lng, kind: s.c.kind } } : {}),
      ...(s.vouch ? { vouch: s.vouch } : {}),
    };
  });
  // The phone shows the first well-reviewed pick (4.2+ from 40+ people), or else the first Google doesn't know:
  // remember that one, so the next ask brings something else.
  const showing = b.strict || b.surprise ? out[0]
    : out.find((o) => (o.rating ?? 0) >= 4.2 && (o.ratingCount ?? 0) >= 40) ?? out.find((o) => o.rating === undefined);
  if (showing) {
    const brand = brandKey(scored.find((x) => x.c.key === showing.key)?.c.name ?? "");
    await prisma.recShown.upsert({
      where: { userId_key: { userId, key: showing.key } },
      create: { userId, key: showing.key, brand }, update: { shownAt: new Date(), brand },
    }).catch(() => undefined);
    if (Math.random() < 0.1) await prisma.recShown.deleteMany({ where: { userId, shownAt: { lt: new Date(Date.now() - 7 * 86_400_000) } } }).catch(() => undefined);
  }
  res.json({ picks: picksIn(out, langFrom(req.get("accept-language")), byAI) });
});

const guideQuery = z.object({
  city: z.string().trim().min(1).max(100),
  country: z.string().trim().max(3).optional(),
  lat: z.coerce.number().min(-90).max(90).optional(),
  lng: z.coerce.number().min(-180).max(180).optional(),
});
/** "A week in Italy": the cities there with the most votes behind them, for the phone to choose from. Free to ask. */
recsRouter.get("/trip/cities", requireAuth, async (req, res) => {
  const country = z.string().trim().regex(/^[A-Za-z]{2}$/).safeParse(req.query.country);
  if (!country.success) return res.status(400).json({ error: "Which country?" });
  const friends = await sharingFriends(me(req).userId);
  const loved = stillLoved(await prisma.visitEntry.findMany({
    where: { userId: { in: [...friends.keys()] }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(me(req).userId), country: { equals: country.data, mode: "insensitive" } },
    select: { ...saidSelect, userId: true, city: true, customArea: true, lat: true, lng: true, applePlaceId: true, customName: true, verdict: true }, orderBy: latestFirst, take: 5000,
  }));
  // A place counts once, however many friends love it.
  const places = latestPerSpot(loved.map(({ userId: _, ...v }) => v));
  res.set("Cache-Control", "private, no-store").json({ cities: tripCities(country.data, places) });
});

const guideTries = slidingWindow(40, 24 * 3_600_000, "recs.guideTries");

/**
 * The city guide (lib/cityPlan.ts): up to 50 places in one city, best first, each with the vote behind it. Friends who
 * share their visits, three or more people on Chili, the big lists, and Google's crowd (live, three searches at most).
 * `crowd: false` means Google wasn't asked or today's allowance is gone, so asking another day can add more.
 */
recsRouter.get("/trip/guide", requireAuth, async (req, res) => {
  const q = guideQuery.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Which city?" });
  const userId = me(req).userId;
  if (!guideTries.take(userId)) return res.status(429).json({ error: "That's a lot of trips for one day. Try again tomorrow." });
  const { city, country, lat, lng } = q.data;
  const inCity = { city: { equals: city, mode: "insensitive" as const }, ...(country ? { OR: [{ country: { equals: country, mode: "insensitive" as const } }, { country: null }] } : {}) };
  const blocked = await blockedIds(userId);
  const [fav, mine, theirs, eaten] = await Promise.all([
    cityFavourites(userId, city, country),
    prisma.visitEntry.findMany({ where: { userId, verdict: { not: null }, ...inCity }, select: { ...saidSelect, customName: true, verdict: true }, orderBy: latestFirst })
      .then((vs) => latestPer(vs, (v) => brandKey(v.customName ?? "")).filter((v) => v.verdict! <= 2)),
    prisma.visitEntry.findMany({
      where: { userId: { notIn: [userId, ...blocked] }, verdict: { gte: 4 }, justMe: false, user: { shareVisits: true }, ...inCity },
      select: visitSelect, orderBy: { visitDate: "desc" }, take: 3000,
    }),
    country ? prisma.visitEntry.findMany({ where: { userId }, select: { verdict: true, answers: true, favoriteItem: true }, orderBy: { visitDate: "desc" }, take: 3000 }) : [],
  ]);
  // What you love that comes from here: tiramisu in Singapore becomes a dinner in Rome.
  const dishes = country ? lovedDishes(eaten, country).slice(0, 3) : [];
  const inputs: PlanInput[] = [];
  for (const p of fav.places) {
    const names = p.friends.map((f) => f.name.trim().split(/\s+/)[0]);
    const line = names.length > 1 ? `${names[0]} and ${names.length - 1} more friend${names.length > 2 ? "s" : ""} loved it`
      : p.best >= 5 ? `${names[0]} is obsessed with it` : `${names[0]} would go back`;
    inputs.push({ name: p.place.name, kind: p.place.experience, place: p.place, vote: { kind: "friend", line }, weight: 8 + Math.min(3, names.length) + (p.best >= 5 ? 1 : 0) });
  }
  // Never fewer than three people, so nobody's visit can be read off a guide.
  const loved = new PlaceIndex<string>();
  for (const v of theirs) { const p = visitPlace(v); if (p) loved.add(p, v.userId); }
  for (const g of loved.groups) {
    const n = new Set(g.items).size;
    if (n >= MIN_PEERS) inputs.push({ name: g.place.name, kind: g.place.experience, place: g.place, vote: { kind: "chili", line: `Loved by ${n} people on Chili` }, weight: 6 + Math.min(3, n / 3) });
  }
  for (const g of guideFor(city)) inputs.push({ name: g.name, kind: g.kind, vote: { kind: "guide", line: g.line, source: g.source, ...(g.url ? { url: g.url } : {}) }, weight: 4 + Math.min(3, g.weight), everyday: g.everyday });
  if (country && dishes.length) {
    // A friend who loved a place here and had that dish. Only friends who share their visits, never a "just me" one.
    const friends = await sharingFriends(userId);
    const plates = friends.size ? await prisma.visitEntry.findMany({
      where: { userId: { in: [...friends.keys()] }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId), ...inCity },
      select: { ...visitSelect, ...saidSelect, favoriteItem: true }, orderBy: latestFirst, take: 3000,
    }) : [];
    for (const v of stillLoved(plates)) {
      const p = visitPlace(v), d = dishes.find((x) => hadDish(v, x.dish, country)), who = friends.get(v.userId);
      if (p && d && who) inputs.push({ name: p.name, kind: p.experience, place: p, vote: { kind: "friend", line: `${who.name.trim().split(/\s+/)[0]} had the ${d.dish} and loved it there` }, weight: 12, dish: d.dish });
    }
  }
  let crowd = false;
  if (lat !== undefined && lng !== undefined) {
    const asks = [{ text: "best restaurants", type: "restaurant", kind: "restaurant" }, { text: "best specialty coffee", type: "cafe", kind: "coffee" }, { text: "best cocktail bar", type: "bar", kind: "bar" }];
    const found = await Promise.all(asks.map(async (a) => ((await spend("google-plan", env.googlePlanDailyCap)) ? googleArea(userId, a, { lat, lng }, 7000, false, 5000) : null)));
    crowd = found.every((f) => f !== null);
    // One more search for the dish they love most: it shares the same daily cap, and is the first to go without.
    const d = dishes[0];
    const plates = d && (await spend("google-plan", env.googlePlanDailyCap)) ? await googleArea(userId, { text: `best ${d.dish}` }, { lat, lng }, 7000, false, 5000) : null;
    for (const g of (plates ?? []).slice(0, 5)) {
      const line = crowdLine(g.rating, g.count);
      if (!line || g.closed || junkType(g.primaryType) || isChain(brandKey(g.name))) continue;
      const kind = /cafe|coffee|bakery|dessert|ice_cream/.test(g.primaryType ?? "") ? "coffee" : /bar$|pub/.test(g.primaryType ?? "") ? "bar" : "restaurant";
      inputs.push({ name: g.name, kind, hint: { lat: g.lat, lng: g.lng }, vote: { kind: "crowd", line: `Comes up for ${d.dish}. ${line}`, source: "Google Maps", ...(g.mapsUri ? { url: g.mapsUri } : {}) }, weight: 5, dish: d.dish });
    }
    found.forEach((rows, i) => {
      for (const g of rows ?? []) {
        const line = crowdLine(g.rating, g.count);
        if (!line || g.closed || junkType(g.primaryType) || isChain(brandKey(g.name))) continue;
        inputs.push({ name: g.name, kind: asks[i].kind, hint: { lat: g.lat, lng: g.lng }, vote: { kind: "crowd", line, source: "Google Maps", ...(g.mapsUri ? { url: g.mapsUri } : {}) }, weight: 2 + Math.min(1.5, qualityScore({ rating: g.rating, count: g.count }) / 3) });
      }
    });
  }
  res.set("Cache-Control", "private, no-store").json({ city, friendCount: fav.friends, crowd, dishes, spots: votesIn(buildPlan(inputs, mine.map((v) => v.customName ?? "")), langFrom(req.headers["accept-language"])) });
});

/**
 * Today's use of the capped lookups behind picks, and whether each city's food press is being read: counts only, for
 * checking whether picks ran out of Google ratings or the press feeds went quiet.
 */
recsRouter.get("/recs/usage", async (_req, res) => {
  const day = new Date().toISOString().slice(0, 10);
  const rows = await prisma.aiUsage.findMany({ where: { day, kind: { in: ["google-rating", "recs-rerank", "recs-tag", "insta", "buzz-read"] } } });
  const used = (k: string) => rows.find((r) => r.kind === k)?.count ?? 0;
  const press = await prisma.buzzCity.findMany({ orderBy: { city: "asc" } });
  res.json({
    day,
    googleRatings: { used: used("google-rating"), cap: env.googleRatingsDailyCap },
    rerank: { used: used("recs-rerank"), cap: env.recsRerankDailyCap },
    instagram: { used: used("insta"), cap: env.instaDailyCap },
    press: press.map((p) => ({ city: p.city, readAt: p.refreshedAt, feedsOk: p.feedsOk, feedsFailed: p.feedsFailed.length, articles: p.articles, mentions: p.mentions })),
    pressReads: { used: used("buzz-read"), cap: env.buzzAiDailyCap },
    // How each kind of Gemini call last went since the server started (status and Google's error code, never content).
    gemini: geminiHealth,
  });
});

/**
 * What food creators on Instagram have been recommending around here lately, found through Google Search (public
 * Instagram posts from creators and businesses are on Google). Shown only to the person who asked, with Google's
 * search chip, and never stored (Gemini grounding terms). The phone resolves the names on Apple Maps, adds the ones in
 * reach to its candidates, and passes the names to /recs/rank as a vote. Only names backed by at least one
 * instagram.com result come back.
 */
recsRouter.post("/recs/instagram", requireAuth, async (req, res) => {
  const q = z.object({
    city: z.string().min(1).max(80),
    area: z.string().max(80).default(""),
    kind: z.enum(["coffee", "bar", "restaurant", ""]).default(""),
  }).safeParse(req.body);
  if (!q.success) return res.status(400).json({ error: "Check the request." });
  const userId = me(req).userId;
  if (!env.geminiApiKey) return res.json({ places: [], searchHtml: "", reason: "off" });
  if (!(await spend(`insta:${userId}`, env.instaPerUser)) || !(await spend("insta", env.instaDailyCap))) {
    return res.json({ places: [], searchHtml: "", reason: "cap" });
  }
  const { city, area, kind } = q.data;
  const what = kind === "coffee" ? "cafés and coffee spots" : kind === "bar" ? "bars and cocktail spots" : kind === "restaurant" ? "restaurants" : "restaurants, cafés and bars";
  const where = area ? `${area}, ${city}` : city;
  const prompt = `Find ${what} in or near ${where} that food creators and food accounts on Instagram have been recommending in the
last three months. Search Instagram posts and Reels (site:instagram.com) and recent roundups of places that are popular on Instagram.
Reply with up to 12 lines and nothing else. Each line exactly: Venue name | why people go, max 8 words.
Only real venues in ${city} that are open. No chains, food courts, hawker stalls or kiosks.`;
  const g = await geminiGrounded(prompt, { timeoutMs: 15_000 });
  if (!g) return res.json({ places: [], searchHtml: "", reason: "no-answer" });
  const fromInstagram = g.sources.filter((s) => /instagram/i.test(s.title) || /instagram\.com/i.test(s.uri)).length;
  const places = fromInstagram ? instaLines(g.text) : [];
  res.json({ places, searchHtml: g.searchHtml, fromInstagram, ...(places.length ? {} : { reason: "no-instagram" }) });
});


/**
 * The places the published guides name in a city (50 Best, MICHELIN, the best coffee lists...), strongest first, with
 * the line to show and a link to the list. The phone looks them up on Apple Maps and adds the ones in reach to its
 * candidates, so Recommend me starts from places someone vouches for, not only from what happens to be nearby.
 */
recsRouter.get("/recs/guide", requireAuth, async (req, res) => {
  const city = String(req.query.city ?? "").slice(0, 80);
  const kind = String(req.query.kind ?? "");
  const limit = Math.min(200, Math.max(1, Number(req.query.limit ?? 60) || 60));
  const lang = langFrom(req.get("accept-language"));
  const places = guideFor(city, ["bar", "restaurant", "coffee"].includes(kind) ? kind : undefined).slice(0, limit);
  res.json({ city, covered: places.length > 0, cities: guideCities().length, places: places.map(({ weight: _w, everyday: _e, local: _l, lead: _d, ...p }) => ({ ...p, line: voteIn(p.line, lang) })) });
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
  if (!(await spend(`word:${userId}`, env.wordPerPersonDaily))) return res.status(429).json({ error: "You've reached today's limit. Please try again tomorrow." });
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
