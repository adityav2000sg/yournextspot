import { Router, type Request } from "express";
import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { langFrom } from "../lib/pushText.js";
import { voteIn } from "../lib/voteText.js";
import { guideFor } from "../lib/guide.js";
import { neighbourPlaces } from "../lib/cityPlan.js";
import { serializeVisit } from "./native.js";
import { closedKeys } from "./visitsSocial.js";

/**
 * R5 "Hot right now": what Chili people logged most in a city over the last 14 days (at least 3 different people,
 * so nobody's visit can be singled out), with which of your friends went. R4 "60-second start": a grid of a city's
 * best-known spots for newcomers to tap the ones they've been. Mounted under /native.
 */
export const discoverRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

// Counted in memory only, so no address is stored. Roomy: a whole office or phone network can share one address.
const starterTries = slidingWindow(300, 3_600_000);

export const HOT_DAYS = 14;
export const HOT_MIN_PEOPLE = 3;

/** A place's identity across people: Apple's id when there is one, else name + city. */
export const placeIdentity = (v: { applePlaceId: string | null; customName: string | null; city: string | null }) =>
  v.applePlaceId || `name:${(v.customName ?? "").trim().toLowerCase()}|${(v.city ?? "").trim().toLowerCase()}`;

/** Rows grouped into hot places: distinct people per place, busiest first, under-threshold places dropped. */
export function hotPlaces<V extends { userId: string; applePlaceId: string | null; customName: string | null; city: string | null }>(
  rows: V[], minPeople = HOT_MIN_PEOPLE,
): { key: string; people: Set<string>; latest: V }[] {
  const by = new Map<string, { key: string; people: Set<string>; latest: V }>();
  for (const v of rows) {
    if (!(v.customName ?? "").trim()) continue;
    const key = placeIdentity(v);
    const g = by.get(key) ?? { key, people: new Set<string>(), latest: v };
    g.people.add(v.userId);
    by.set(key, g);
  }
  return [...by.values()].filter((g) => g.people.size >= minPeople).sort((a, b) => b.people.size - a.people.size);
}

discoverRouter.get("/hot", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const city = String(req.query.city ?? "").trim().slice(0, 80);
  const lat = Number(req.query.lat), lng = Number(req.query.lng);
  const near = Number.isFinite(lat) && Number.isFinite(lng);
  if (!city && !near) return res.status(400).json({ error: "Which city?" });
  const since = new Date(Date.now() - HOT_DAYS * 86_400_000);
  // About 20 km around the point, or the city by name.
  const where: Prisma.VisitEntryWhereInput = {
    createdAt: { gte: since }, verdict: { gte: 3 }, justMe: false,
    ...(near ? { lat: { gte: lat - 0.18, lte: lat + 0.18 }, lng: { gte: lng - 0.22, lte: lng + 0.22 } } : { city: { equals: city, mode: "insensitive" } }),
  };
  const rows = await prisma.visitEntry.findMany({ where, orderBy: { createdAt: "desc" }, take: 5000 });
  const groups = hotPlaces(rows);
  const closed = await closedKeys(groups.map((g) => g.key));
  const [blocked, friendRows] = await Promise.all([
    blockedIds(userId),
    prisma.friendship.findMany({ where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] }, select: { requesterId: true, addresseeId: true } }),
  ]);
  const friends = new Set(friendRows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)).filter((id) => !blocked.has(id)));
  const top = groups.filter((g) => !closed.has(g.key)).slice(0, 15);
  const friendIds = [...new Set(top.flatMap((g) => [...g.people].filter((p) => friends.has(p))))];
  const names = new Map((await prisma.user.findMany({ where: { id: { in: friendIds }, shareVisits: true }, select: { id: true, displayName: true } })).map((u) => [u.id, u.displayName ?? "Friend"]));
  res.set("Cache-Control", "private, max-age=300").json({
    days: HOT_DAYS,
    places: top.map((g) => ({
      key: g.key,
      place: serializeVisit(g.latest).place,
      people: g.people.size,
      friends: [...g.people].filter((p) => names.has(p)).map((p) => names.get(p)!).slice(0, 3),
    })),
  });
});

const POPULAR = "Popular on Chili";
const popularIn = { en: POPULAR, es: "Popular en Chili", "pt-BR": "Popular no Chili", "pt-PT": "Popular no Chili", pl: "Popularne w Chili" };

/** A kind with fewer than this of the city's own is topped up from the city next door. */
const ENOUGH = 4;

/** R4: up to 24 places someone new in this city has likely been to: guide favourites first, then Chili's most-logged. */
discoverRouter.get("/starter", async (req, res) => {
  // No account needed: someone setting the app up gets places to try before they make one. Nothing in the answer is about
  // the person asking, and "Popular on Chili" only ever names places at least three people logged.
  if (!starterTries.take(`ip:${req.ip}`)) return res.status(429).json(TOO_MANY);
  const city = String(req.query.city ?? "").trim().slice(0, 80);
  if (!city) return res.status(400).json({ error: "Which city?" });
  const lang = langFrom(req.headers["accept-language"]);
  const guide = guideFor(city).slice(0, 40);
  const popular = await prisma.$queryRaw<{ name: string; kind: string | null; area: string | null; n: number }[]>(Prisma.sql`
    SELECT "customName" AS name, MAX("customCategory"::text) AS kind, MAX("customArea") AS area, COUNT(DISTINCT "userId")::int AS n
    FROM "VisitEntry"
    WHERE lower(city) = lower(${city}) AND "customName" IS NOT NULL AND verdict IS NOT NULL AND NOT "justMe"
    GROUP BY "customName" HAVING COUNT(DISTINCT "userId") >= ${HOT_MIN_PEOPLE}
    ORDER BY n DESC LIMIT 24`);
  const out: { name: string; kind: string; area: string | null; why: string }[] = [];
  const seen = new Set<string>();
  const add = (name: string, kind: string, area: string | null, why: string) => {
    const k = name.trim().toLowerCase();
    if (!k || seen.has(k) || out.length >= 24) return;
    seen.add(k);
    out.push({ name, kind, area, why });
  };
  // Mix the two so the grid isn't all fine dining: alternate guide picks with places locals log.
  for (let i = 0; out.length < 24 && (i < guide.length || i < popular.length); i++) {
    if (popular[i]) add(popular[i].name, popular[i].kind ?? "restaurant", popular[i].area, POPULAR);
    if (guide[i]) add(guide[i].name, guide[i].kind, null, guide[i].line);
  }
  // Gurugram, Jersey City: no list names them, and the city beside them has hundreds. Those come last, each saying its
  // city. Only for an app that sends its country, because one that doesn't would call them places in this city.
  const lat = Number(req.query.lat || NaN), lng = Number(req.query.lng || NaN), country = String(req.query.country ?? "").trim();
  const short = (["restaurant", "coffee", "bar"] as const).filter((k) => out.filter((p) => p.kind === k).length < ENOUGH);
  const beside = country && Number.isFinite(lat) && Number.isFinite(lng) ? neighbourPlaces({ lat, lng }, country, city, short) : [];
  res.set("Cache-Control", "private, max-age=3600").vary("Accept-Language").json({
    city, places: [
      ...out.map((p) => p.why === POPULAR ? { ...p, by: "chili", why: popularIn[lang] } : { ...p, by: "guide", why: voteIn(p.why, lang) }),
      ...beside.filter((p) => !seen.has(p.name.trim().toLowerCase())).map((p) => ({ name: p.name, kind: p.kind, area: null, by: "guide", why: voteIn(p.line, lang), city: p.city })),
    ],
  });
});
