import { NOT_REPORTED } from "../lib/moderation.js";
import { Router } from "express";
import { z } from "zod";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { readTrip } from "../lib/askTrip.js";
import { filtersSchema, understand, withoutBooking, withoutChat } from "../lib/askChili.js";
import { choosable, choose, isQuick, notAgain, suitsOccasion } from "../lib/askPick.js";
import { KIND_OF, ate, crowdQuery, isKind, priceFits, unproven, wantOf } from "../lib/askPlaces.js";
import { buildPlan, citiesNear, isStarred, type PlanInput } from "../lib/cityPlan.js";
import { guideFor } from "../lib/guide.js";
import { PlaceIndex, brandKey, metres } from "../lib/placeMatch.js";
import { langFrom } from "../lib/pushText.js";
import { crowdLine, isChain, junkType, qualityScore } from "../lib/recsEngine.js";
import { blockedIds } from "../lib/social.js";
import { votesIn } from "../lib/voteText.js";
import { prisma } from "../prisma.js";
import { latestFirst, latestPer, saidSelect, stillLoved } from "../lib/friendStats.js";
import { sealedFor } from "../lib/sealed.js";
import { sharingFriends, visitPlace, visitSelect } from "./friendMatches.js";
import { MIN_PEERS, googleArea } from "./recs.js";

export const askRouter = Router();
const asks = slidingWindow(60, 24 * 3_600_000, "ask.understand");

const body = z.object({
  question: z.string().trim().min(1).max(300),
  today: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  previous: filtersSchema.nullish(),
  /** This phone can book: it knows the "book" intent. */
  booking: z.boolean().default(false),
  /** This phone holds a conversation: it knows "chat", and sends their own earlier words and the places just suggested. */
  talk: z.boolean().default(false),
  said: z.array(z.string().trim().min(1).max(300)).max(6).default([]),
  shown: z.array(z.string().trim().min(1).max(120)).max(6).default([]),
});

/** What a question means, as filters the phone can search with. `filters: null` means: match the words on the phone. */
askRouter.post("/ask/understand", requireAuth, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const parsed = body.safeParse(req.body);
  // The phone's own date, within a day of ours, so "yesterday" is right in every time zone.
  if (!parsed.success || !(Math.abs(Date.parse(`${parsed.data.today}T12:00:00Z`) - Date.now()) < 48 * 3_600_000)) {
    return res.status(400).json({ error: "Ask in a few words." });
  }
  const { question, today, previous, booking, talk, said, shown } = parsed.data;
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  if (!asks.take(userId)) return res.json({ filters: null });
  let filters = await understand(question, today, previous, { said, shown });
  if (filters && !booking) filters = withoutBooking(filters);
  if (filters && !talk) filters = withoutChat(filters);
  res.json({ filters });
});

const tripAsks = slidingWindow(30, 24 * 3_600_000, "ask.trip");
const tripBody = z.object({ sentence: z.string().trim().min(1).max(300), today: z.string().regex(/^\d{4}-\d{2}-\d{2}$/) });
/** Where a trip's sentence goes and when. `trip: null` means: go by what the phone read itself. The sentence isn't kept. */
askRouter.post("/ask/trip", requireAuth, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const b = tripBody.safeParse(req.body);
  if (!b.success || !(Math.abs(Date.parse(`${b.data.today}T12:00:00Z`) - Date.now()) < 48 * 3_600_000)) return res.status(400).json({ error: "Say it in a few words." });
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  if (!tripAsks.take(userId)) return res.json({ trip: null });
  res.json({ trip: await readTrip(b.data.sentence, b.data.today) });
});

const month = z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/);
const bookingBody = z.object({ key: z.string().uuid(), month });
/** The phone's own month, give or take a day around the turn of it. */
const isNow = (m: string) => [-1, 0, 1].some((d) => new Date(Date.now() + d * 86_400_000).toISOString().slice(0, 7) === m);

/**
 * Booking by asking is Pro's; everyone else has one a month. It's kept here so a new phone doesn't start it again.
 * No place, day or company is kept: only that the month's one is in use, and by which request. The same request can be
 * sent again (another time, another place when the first was full) and is still the same one.
 */
askRouter.get("/ask/bookings", requireAuth, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const m = month.safeParse(req.query.month);
  if (!m.success || !isNow(m.data)) return res.status(400).json({ error: "Which month?" });
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  const row = await prisma.askBooking.findUnique({ where: { userId_month: { userId, month: m.data } } });
  res.json({ key: row?.key ?? null });
});
askRouter.post("/ask/bookings", requireAuth, async (req, res) => {
  const b = bookingBody.safeParse(req.body);
  if (!b.success || !isNow(b.data.month)) return res.status(400).json({ error: "Which month?" });
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  const { key, month: m } = b.data;
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { proUntil: true } });
  // While they have Pro nothing is counted, so the month's one is still there if Pro ends.
  if (user?.proUntil && user.proUntil > new Date()) return res.json({ ok: true, key: null });
  // One row a month, whoever gets there first, so two phones at once can't both have it.
  await prisma.askBooking.createMany({ data: [{ userId, month: m, key }], skipDuplicates: true });
  const row = await prisma.askBooking.findUnique({ where: { userId_month: { userId, month: m } } });
  res.json({ ok: row?.key === key, key: row?.key ?? null });
});
/** They were full: it didn't get them a table, so it doesn't count. */
askRouter.delete("/ask/bookings/:key", requireAuth, async (req, res) => {
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  await prisma.askBooking.deleteMany({ where: { userId, key: String(req.params.key) } });
  res.json({ ok: true });
});

const placesBody = z.object({
  filters: filtersSchema,
  /** The city, as the phone's map names it. Can be left out when they said "near me". */
  city: z.string().trim().max(100).default(""),
  country: z.string().trim().regex(/^[A-Za-z]{2}$/).optional(),
  lat: z.number().min(-90).max(90).optional(),
  lng: z.number().min(-180).max(180).optional(),
  /** Every place already suggested in this conversation: none of them again. */
  not: z.array(z.string().trim().min(1).max(120)).max(60).default([]),
  /** Their own words in this conversation, oldest first, only with their yes to Claude. The answer then comes with a line of its own. */
  said: z.array(z.string().trim().min(1).max(300)).max(6).default([]),
  today: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
}).refine((b) => (b.lat === undefined) === (b.lng === undefined) && (b.filters.nearMe ? b.lat !== undefined : b.city.length > 0));
const placeAsks = slidingWindow(60, 24 * 3_600_000, "ask.places");
const WALK_M = 2_500, CITY_M = 7_000, NEXT_CITY_M = 100_000;

/**
 * "Ramen in Tokyo", "a quiet bar near me": up to six places, best first, each with the vote behind it. Friends who
 * share their visits, three or more people on Chili, the big lists, then Google's crowd (one search, inside the caps).
 * `crowd: false` means Google wasn't asked. `unproven` is what was asked for that no vote here speaks to.
 * Nothing at all: `nearby` is the closest city that does have an answer to the same question, within 100 km, or null.
 */
askRouter.post("/ask/places", requireAuth, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const parsed = placesBody.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Which city?" });
  const { filters: f, city, country, lat, lng, not, said, today } = parsed.data;
  // Never a place for an allergy question, whatever the phone sends.
  if (f.intent === "safety") return res.status(400).json({ error: "Please ask the restaurant about allergies." });
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  if (!placeAsks.take(userId)) return res.status(429).json({ error: "That's a lot of questions for one day. Try again tomorrow." });

  const at = lat !== undefined && lng !== undefined ? { lat, lng } : null;
  const near = f.nearMe && at ? at : null;
  // An occasion is worth crossing town for. A coffee isn't.
  const NEAR_M = f.occasion || f.price === "special" ? CITY_M : WALK_M;
  const again = notAgain(not);
  const [friends, blocked] = await Promise.all([sharingFriends(userId), blockedIds(userId)]);
  const want = wantOf(f), kind = KIND_OF[f.kind];
  const kindFits = (k: string) => !kind || k === kind || (kind === "coffee" && k === "cafe");

  /** Everyone's votes in one city, or around one spot, Google's crowd aside. */
  const votesFor = async (city: string, country: string | undefined, near: { lat: number; lng: number } | null) => {
    const dLat = NEAR_M / 111_320, dLng = near ? NEAR_M / (111_320 * Math.max(0.2, Math.cos((near.lat * Math.PI) / 180))) : 0;
    const here = near
      ? { lat: { gte: near.lat - dLat, lte: near.lat + dLat }, lng: { gte: near.lng - dLng, lte: near.lng + dLng } }
      : { city: { equals: city, mode: "insensitive" as const }, ...(country ? { OR: [{ country: { equals: country, mode: "insensitive" as const } }, { country: null }] } : {}) };
    const [visits, everyone] = await Promise.all([
      prisma.visitEntry.findMany({ where: { userId, ...here }, select: { ...saidSelect, customName: true, verdict: true }, orderBy: latestFirst, take: 3000 }),
      prisma.visitEntry.findMany({
        where: { userId: { notIn: [userId, ...blocked] }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId), user: { shareVisits: true }, ...here },
        select: { ...visitSelect, ...saidSelect, favoriteItem: true }, orderBy: latestFirst, take: 8000,
      }),
    ]);
    // Your last word on each place (a visit you never rated doesn't count as one), and the places people still love.
    const mine = [...latestPer(visits.filter((v) => v.verdict !== null), (v) => brandKey(v.customName ?? "")), ...visits.filter((v) => v.verdict === null)];
    const theirs = stillLoved(everyone);

    const inputs: PlanInput[] = [];
    const groups = new PlaceIndex<{ who: string; verdict: number; had: boolean }>();
    for (const v of theirs) {
      const p = visitPlace(v);
      if (p && kindFits(p.experience)) groups.add(p, { who: v.userId, verdict: v.verdict ?? 4, had: !!want && ate(v, want) });
    }
    for (const g of groups.groups) {
      const itself = !want || isKind(g.place, want);
      const ok = g.items.filter((i) => itself || i.had);
      const pals = [...new Set(ok.filter((i) => friends.has(i.who)).map((i) => i.who))];
      if (pals.length) {
        const first = (id: string) => friends.get(id)!.name.trim().split(/\s+/)[0];
        // The one who had the dish leads, since theirs is the vote that answers the question.
        const had = pals.find((id) => ok.some((i) => i.who === id && i.had));
        const lead = had ?? pals[0], more = pals.length - 1;
        const line = had && f.dishes.length ? `${first(lead)} had the ${want!.label} and loved it`
          : more ? `${first(lead)} and ${more} more friend${more > 1 ? "s" : ""} loved it`
          : ok.find((i) => i.who === lead)!.verdict >= 5 ? `${first(lead)} is obsessed with it` : `${first(lead)} would go back`;
        inputs.push({ name: g.place.name, kind: g.place.experience, place: g.place, vote: { kind: "friend", line }, weight: 8 + Math.min(3, pals.length) + (had ? 3 : 0) });
      }
      // Never fewer than three people, and three who had it when it's about a dish, so nobody's visit can be read off.
      const n = new Set(ok.map((i) => i.who)).size;
      if (n >= MIN_PEERS) inputs.push({ name: g.place.name, kind: g.place.experience, place: g.place, vote: { kind: "chili", line: `Loved by ${n} people on Chili` }, weight: 6 + Math.min(3, n / 3) });
    }
    if (city) for (const g of guideFor(city, kind ?? undefined)) {
      if (want && !isKind({ name: g.name }, want)) continue;
      inputs.push({ name: g.name, kind: g.kind, vote: { kind: "guide", line: g.line, source: g.source, ...(g.url ? { url: g.url } : {}) }, weight: 4 + Math.min(3, g.weight), everyday: g.everyday });
    }
    return { inputs, mine };
  };
  const prices = new Map<string, boolean | null>();
  const google = new Map<string, { priceLevel?: string; primaryType?: string }>();
  /** Best first, without anywhere they disliked, or have been when they want somewhere new. */
  const rank = (inputs: PlanInput[], mine: { customName: string | null; verdict: number | null }[], near: { lat: number; lng: number } | null) => {
    // Starred tables lead only when they want somewhere special. Otherwise two at most lead, and none show when it should be cheap.
    const spots = buildPlan(inputs, [...mine.filter((v) => (v.verdict ?? 3) <= 2 || f.isNew).map((v) => v.customName ?? ""), ...not], f.price === "special" || f.occasion ? 6 : 2, f.price !== "special").filter((s) => {
      if (again.has(brandKey(s.name))) return false;
      // A dinner is never a café, whoever loves it and however many places have been turned down.
      if (!suitsOccasion(f, s.kind)) return false;
      // Nobody takes an occasion to a takeaway counter, whoever loves it.
      if (f.occasion && !want && isQuick(s.name, google.get(brandKey(s.name))?.primaryType)) return false;
      if (f.price === "cheap" && isStarred(s)) return false;
      // Google says it's the wrong price, or it can't be placed when they asked for near here.
      if (prices.get(brandKey(s.name)) === false) return false;
      const spot = s.place?.lat != null ? s.place : s.hint;
      return !near || (!!spot && metres(near, { lat: spot.lat ?? null, lng: spot.lng ?? null }) <= NEAR_M);
    });
    // Known to be the right price comes before a price nobody has written down.
    if (f.price !== "any") spots.sort((a, b) => Number(prices.get(brandKey(b.name)) === true) - Number(prices.get(brandKey(a.name)) === true));
    // "Where should I eat?" names no kind, so restaurants lead, then cafés, and bars come last.
    return kind || want ? spots : (["restaurant", "coffee", "bar"] as const).flatMap((k) => spots.filter((s) => s.kind === k));
  };

  const { inputs, mine } = await votesFor(city, country, near);
  let crowd = false;
  if (at) {
    const rows = await googleArea(userId, crowdQuery(f), at, near ? NEAR_M : CITY_M, false, 5000);
    crowd = rows !== null;
    rows?.forEach((g, i) => {
      const line = crowdLine(g.rating, g.count);
      if (!line || g.closed || junkType(g.primaryType) || isChain(brandKey(g.name))) return;
      const k = /cafe|coffee|bakery|dessert|ice_cream/.test(g.primaryType ?? "") ? "coffee" : /bar$|pub/.test(g.primaryType ?? "") ? "bar" : "restaurant";
      if (!kindFits(k)) return;
      prices.set(brandKey(g.name), priceFits(g.priceLevel, f.price));
      google.set(brandKey(g.name), { priceLevel: g.priceLevel, primaryType: g.primaryType });
      inputs.push({ name: g.name, kind: k, hint: { lat: g.lat, lng: g.lng }, vote: { kind: "crowd", line: want ? `Comes up for ${want.label}. ${line}` : line, source: "Google Maps", ...(g.mapsUri ? { url: g.mapsUri } : {}) }, weight: 2 + Math.min(1.5, qualityScore({ rating: g.rating, count: g.count }) / 3) - i * 0.02 });
    });
  }

  const been = new Set(mine.map((v) => brandKey(v.customName ?? "")));
  let spots = rank(inputs, mine, near);

  // In a conversation, the ones that suit what they said come first, with a line to go with them. Every place is one of
  // ours, with a vote behind it; which three is all that's asked. Without an answer, our own order stands.
  let say = "";
  if (said.length && today && spots.length) {
    const top = spots.slice(0, 40);
    const chosen = await choose(said, today, city, f, not.slice(-12), top.map((s) => choosable(s, google.get(brandKey(s.name)))));
    if (chosen) { spots = chosen.picks.map((i) => top[i]); say = chosen.say; }
  }

  // Nothing here: the closest city that can answer, looked at properly, so "Try Salzburg" never leads to another no.
  let nearby: { city: string; country: string } | null = null;
  if (!spots.length && at) {
    const around = citiesNear(at, NEXT_CITY_M, near ? "" : city).slice(0, 5);
    for (const c of around) {
      const there = await votesFor(c.name, c.country, null);
      if (rank(there.inputs, there.mine, null).length) { nearby = { city: c.name, country: c.country }; break; }
    }
  }
  const lang = langFrom(req.headers["accept-language"]);
  res.json({
    spots: votesIn(spots.slice(0, 6), lang).map((s) => ({ ...s, been: been.has(brandKey(s.name)), priceKnown: f.price === "any" || prices.get(brandKey(s.name)) === true })),
    total: spots.length, crowd, unproven: unproven(said.length ? { ...f, vibes: [] } : f, lang), nearby, ...(say ? { say } : {}),
  });
});
