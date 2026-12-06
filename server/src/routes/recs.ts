import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";

/**
 * Smart picks for "Surprise me". The phone sends nearby candidates (from Apple Maps, free) and a summary of the
 * person's taste; we answer with the best few, best first, each with a reason.
 * 1. What each place actually is: Gemini Flash-Lite tags every venue once (setting, price tier, vibe, cuisine,
 *    who goes, chain, how well known) and we keep our own tags for everyone. Only untagged places cost anything.
 * 2. Quality gate: kiosks, vending machines and food courts never; mall units and chains only for people who like them.
 * 3. Taste: price, setting, vibe and cuisine learnt from what you loved and disliked, onboarding answers and
 *    every "Not for me".
 * 4. People like you: others who loved the places you loved, and what else they loved nearby.
 * 5. A live Google rating check on the final few (not stored; capped per day) drops poorly rated places.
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
  }).default({}),
  notForMe: z.object({
    tooCasual: z.number().int().min(0).default(0),
    mall: z.number().int().min(0).default(0),
    pricey: z.number().int().min(0).default(0),
    cuisines: z.array(z.string().max(60)).max(12).default([]),
  }).default({}),
  rejected: z.array(z.string().max(200)).max(200).default([]),
});

type Tag = { key: string; name: string; city: string; setting: string; priceTier: number; vibes: string[]; cuisine: string; crowd: string; chain: boolean; reputation: number; blurb: string };

const SETTINGS = ["hawker", "food_court", "mall", "standalone", "hotel", "destination", "kiosk"];
const VIBES = ["aesthetic", "design-led", "cosy", "date-night", "lively", "casual", "upscale", "hidden-gem", "institution", "family", "work-friendly", "view", "outdoor", "late-night", "quick-bite"];

async function spend(kind: string, cap: number): Promise<boolean> {
  const day = new Date().toISOString().slice(0, 10);
  const row = await prisma.aiUsage.upsert({ where: { day_kind: { day, kind } }, create: { day, kind, count: 1 }, update: { count: { increment: 1 } } });
  return row.count <= cap;
}

/** Tags the places we haven't seen yet, in one Gemini call. */
async function tagMissing(places: Cand[], city: string): Promise<void> {
  if (!env.geminiApiKey || places.length === 0) return;
  if (!(await spend("recs-tag", env.recsAiDailyCap))) return;
  const list = places.map((p, i) => `${i + 1}. key=${p.key} | ${p.name} | ${p.kind}${p.cuisine ? ", " + p.cuisine : ""} | ${p.area}, ${city}`).join("\n");
  const prompt = `You describe food and drink venues for a recommendation app. For each venue below, use what you know
about it if you recognise it; otherwise infer carefully from its name, kind and area. Be honest: reputation 0 if you
don't know it.
- setting: one of ${SETTINGS.join(", ")} (mall = a unit inside a shopping mall; kiosk = vending machine, stall cart, takeaway counter; destination = a place people travel for)
- priceTier: 1 cheap, 2 moderate, 3 pricey, 4 very expensive (for that city)
- vibes: up to 3 of ${VIBES.join(", ")}
- cuisine: short, e.g. "Japanese", "Specialty coffee", "Cocktails", "Hawker"
- crowd: locals, mixed or visitors
- chain: true if it's a chain or franchise with many branches
- reputation: 0 unknown, 1 known locally, 2 well regarded, 3 acclaimed (awards, guides, famous)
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
        chain: { type: "BOOLEAN" }, reputation: { type: "INTEGER" }, blurb: { type: "STRING" },
      },
      required: ["key", "setting", "priceTier", "vibes", "cuisine", "crowd", "chain", "reputation", "blurb"],
    },
  };
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${env.receiptAiModel}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": env.geminiApiKey },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        generationConfig: { temperature: 0, responseMimeType: "application/json", responseSchema: schema, maxOutputTokens: 6000 },
      }),
      signal: AbortSignal.timeout(20_000),
    });
    if (!r.ok) return;
    const data = (await r.json()) as { candidates?: { content?: { parts?: { text?: string }[] } }[] };
    const rows = JSON.parse(data.candidates?.[0]?.content?.parts?.map((p) => p.text ?? "").join("") ?? "[]") as Partial<Tag>[];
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
      };
      await prisma.placeTag.upsert({ where: { key: p.key }, create: { key: p.key, ...tag }, update: { ...tag, taggedAt: new Date() } });
    }
  } catch { /* no tags this time: the phone falls back to its own pick */ }
}

/** A live rating from Google for one place (shown with Google's name, never stored). */
async function googleRating(p: Cand): Promise<{ rating: number; count: number } | null> {
  if (!env.googlePlacesKey || !(await spend("google-rating", env.googleRatingsDailyCap))) return null;
  try {
    const r = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": "places.rating,places.userRatingCount,places.businessStatus" },
      body: JSON.stringify({ textQuery: p.name, maxResultCount: 1, locationBias: { circle: { center: { latitude: p.lat, longitude: p.lng }, radius: 150 } } }),
      signal: AbortSignal.timeout(6000),
    });
    if (!r.ok) return null;
    const d = (await r.json()) as { places?: { rating?: number; userRatingCount?: number; businessStatus?: string }[] };
    const g = d.places?.[0];
    if (!g || g.businessStatus === "CLOSED_PERMANENTLY") return g ? { rating: 0, count: 9999 } : null;
    return g.rating ? { rating: g.rating, count: g.userRatingCount ?? 0 } : null;
  } catch { return null; }
}

const nice = (s: string) => s.replace(/[-_]/g, " ");

recsRouter.post("/recs/rank", requireAuth, async (req, res) => {
  const parsed = body.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Check the request." });
  const b = parsed.data;
  const userId = me(req).userId;
  const rejected = new Set(b.rejected);
  const candidates = b.candidates.filter((c) => !rejected.has(c.key));

  // 1. Tags, creating any we're missing (one Gemini call, at most 30 places).
  const all = [...candidates, ...b.loved, ...b.disliked];
  const have = new Map((await prisma.placeTag.findMany({ where: { key: { in: all.map((c) => c.key) } } })).map((t) => [t.key, t as Tag]));
  const missing = all.filter((c, i, a) => !have.has(c.key) && a.findIndex((x) => x.key === c.key) === i).slice(0, 30);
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

  // 4. People like you: those who loved what you loved, and how many of them loved each candidate.
  const peerBoost = new Map<string, number>();
  if (b.loved.length) {
    const shared = await prisma.visitEntry.groupBy({
      by: ["userId"], where: { applePlaceId: { in: b.loved.map((c) => c.key) }, verdict: { gte: 4 }, userId: { not: userId } }, _count: true,
    });
    if (shared.length) {
      const weight = new Map(shared.map((s) => [s.userId, Math.log1p(s._count)]));
      const hits = await prisma.visitEntry.findMany({
        where: { userId: { in: [...weight.keys()] }, applePlaceId: { in: candidates.map((c) => c.key) }, verdict: { gte: 4 } },
        select: { userId: true, applePlaceId: true },
      });
      for (const h of hits) if (h.applePlaceId) peerBoost.set(h.applePlaceId, (peerBoost.get(h.applePlaceId) ?? 0) + (weight.get(h.userId) ?? 0));
    }
  }

  // 2 + 3. Gate and score.
  type Scored = { c: Cand; t?: Tag; score: number; reason: string };
  const scored: Scored[] = [];
  for (const c of candidates) {
    const t = have.get(c.key);
    let score = c.website ? 0.5 : 0;
    let reason = "";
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
      // The reason: the loved place it's most like, else what stands out.
      const twin = loved
        .map((l) => ({ l, n: l.vibes.filter((v) => t.vibes.includes(v)).length + (l.setting === t.setting ? 1 : 0) + (l.cuisine === t.cuisine ? 1 : 0) }))
        .sort((a, b2) => b2.n - a.n)[0];
      const like = loved.find((l) => l.key === twin?.l.key);
      if (twin && twin.n >= 2 && like) {
        const shared = t.vibes.filter((v) => like.vibes.includes(v)).slice(0, 2).map(nice);
        reason = `Because you loved ${like.name}${shared.length ? `: same ${shared.join(", ")} feel` : ""}`;
      } else if (t.reputation >= 2) reason = t.blurb || "Well regarded, and new to you";
      else if (vibeHits.length) reason = `Your kind of ${nice(vibeHits[0])} spot`;
      else reason = t.blurb;
    }
    const peers = peerBoost.get(c.key) ?? 0;
    if (peers > 0) { score += Math.min(3, 1.5 * peers); reason = "People with your taste loved it"; }
    scored.push({ c, t, score, reason });
  }
  scored.sort((a, b2) => b2.score - a.score);

  // 5. A live Google rating on the top few: drop the poorly rated, keep the rating to show.
  const out: { key: string; score: number; reason: string; rating?: number; ratingCount?: number; tags?: { setting: string; priceTier: number; vibes: string[] } }[] = [];
  for (const s of scored.slice(0, 8)) {
    let g: { rating: number; count: number } | null = null;
    if (out.length < 3) {
      g = await googleRating(s.c);
      if (g && g.count >= 30 && g.rating < 4.0) continue;
    }
    out.push({
      key: s.c.key, score: Math.round(s.score * 100) / 100, reason: s.reason,
      ...(g && g.rating > 0 ? { rating: g.rating, ratingCount: g.count } : {}),
      ...(s.t ? { tags: { setting: s.t.setting, priceTier: s.t.priceTier, vibes: s.t.vibes } } : {}),
    });
    if (out.length === 5) break;
  }
  res.json({ picks: out });
});
