import { NOT_REPORTED } from "../lib/moderation.js";
import { Router, type Request } from "express";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { latestFirst, saidSelect, stillLoved } from "../lib/friendStats.js";
import { blockedIds } from "../lib/social.js";
import { sealedFor } from "../lib/sealed.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { PlaceIndex, metres, type MatchPlace } from "../lib/placeMatch.js";
import { guideFor } from "../lib/guide.js";
import { langFrom } from "../lib/pushText.js";
import { pickTogether, type TogetherPerson } from "../lib/together.js";

/**
 * Friend matches and travel lists.
 *
 * - GET /native/friends/matches: "You and Priya both want to try Burnt Ends" (both saved it to a list,
 *   theirs is one you may see, and neither has been) and "You've both been to Candlenut" (both logged it).
 * - GET /native/friends/city?city=London&country=GB: friends' favourites in a city, for when you land there.
 *
 * Only accepted friends who have "Let friends see my visits" on, and never anyone blocked either way.
 * Places match by Apple's place ID, or by the same name within 200 m (older saves and other phones).
 */
export const friendMatchesRouter = Router();

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}


/** What this person may know of friends' lists: the ones shared with a link, and the ones they're on. Never a hit list, and never a list kept to oneself. */
const openTo = (viewer: string) => ({ clientKey: { not: "hit-list" }, OR: [{ shared: true }, { members: { some: { userId: viewer } } }] });
/**
 * Both said yes to "Tell friends when you both want to try a place?" (User.tellMatches): then every list of theirs may be
 * compared, but only a place this person saved too may ever come out of it. Either one's no, or no answer, and neither hears.
 */
const comparable = (viewer: { id: string; yes: boolean }) => (viewer.yes ? { OR: [openTo(viewer.id), { user: { tellMatches: true } }] } : openTo(viewer.id));
const saidYes = async (id: string) => (await prisma.user.findUnique({ where: { id }, select: { tellMatches: true } }))?.tellMatches === true;

type Person = { id: string; name: string; avatarVersion: number | null };

function person(u: { id: string; displayName: string | null; avatarAt?: Date | null }): Person {
  return { id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null };
}

export function visitPlace(v: {
  applePlaceId: string | null; googlePlaceId: string | null; customName: string | null; id: string; customCategory: string | null;
  customCuisine: string | null; customArea: string | null; city: string | null; country: string | null; lat: number | null; lng: number | null;
}): MatchPlace | null {
  if (!v.customName) return null;
  return {
    key: v.applePlaceId ?? v.googlePlaceId ?? v.customName ?? v.id,
    name: v.customName,
    experience: v.customCategory ?? "restaurant",
    cuisine: v.customCuisine,
    area: v.customArea,
    city: v.city,
    country: v.country,
    lat: v.lat,
    lng: v.lng,
    applePlaceId: v.applePlaceId,
  };
}

export function listPlace(placeKey: string, raw: unknown): MatchPlace | null {
  if (!raw || typeof raw !== "object") return null;
  const p = raw as Record<string, unknown>;
  if (typeof p.name !== "string" || !p.name) return null;
  const num = (x: unknown) => (typeof x === "number" && Number.isFinite(x) ? x : null);
  const str = (x: unknown) => (typeof x === "string" ? x : null);
  return {
    key: str(p.key) ?? placeKey,
    name: p.name,
    experience: str(p.experience) ?? "restaurant",
    cuisine: str(p.cuisine),
    area: str(p.area),
    city: str(p.city),
    country: str(p.country),
    lat: num(p.lat),
    lng: num(p.lng),
    applePlaceId: str(p.applePlaceId),
  };
}

export const visitSelect = {
  id: true, userId: true, applePlaceId: true, googlePlaceId: true, customName: true, customCategory: true, customCuisine: true,
  customArea: true, city: true, country: true, lat: true, lng: true, verdict: true, visitDate: true, note: true,
} as const;

/** Friends who share their visits, minus anyone blocked either way. */
export async function sharingFriends(userId: string) {
  const [rows, blocked] = await Promise.all([
    prisma.friendship.findMany({
      where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
      include: {
        requester: { select: { id: true, displayName: true, avatarAt: true, shareVisits: true } },
        addressee: { select: { id: true, displayName: true, avatarAt: true, shareVisits: true } },
      },
    }),
    blockedIds(userId),
  ]);
  const friends = new Map<string, Person>();
  for (const r of rows) {
    const other = r.requesterId === userId ? r.addressee : r.requester;
    if (!blocked.has(other.id) && other.shareVisits) friends.set(other.id, person(other));
  }
  return friends;
}

friendMatchesRouter.get("/friends/matches", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const friends = await sharingFriends(userId);
  const ids = [...friends.keys()];
  if (ids.length === 0) return res.json({ bothWant: [], bothBeen: [] });
  const yes = await saidYes(userId);

  const [myVisits, myItems, theirVisits, theirItems] = await Promise.all([
    prisma.visitEntry.findMany({ where: { userId, verdict: { not: null } }, select: visitSelect, orderBy: { visitDate: "desc" }, take: 3000 }),
    prisma.placeListItem.findMany({ where: { list: { userId } }, select: { placeKey: true, place: true, createdAt: true, list: { select: { name: true } } }, take: 3000 }),
    prisma.visitEntry.findMany({ where: { userId: { in: ids }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId) }, select: visitSelect, orderBy: { visitDate: "desc" }, take: 6000 }),
    prisma.placeListItem.findMany({ where: { list: { userId: { in: ids }, ...comparable({ id: userId, yes }) } }, select: { placeKey: true, place: true, createdAt: true, list: { select: { userId: true } } }, take: 6000 }),
  ]);

  // Everything goes into one index, so the same venue lines up across people however it was saved.
  type Entry =
    | { who: "me"; kind: "visit"; verdict: number; at: Date }
    | { who: "me"; kind: "list"; list: string; at: Date }
    | { who: string; kind: "visit"; verdict: number; at: Date }
    | { who: string; kind: "list"; at: Date };
  const index = new PlaceIndex<Entry>();
  for (const v of myVisits) { const p = visitPlace(v); if (p) index.add(p, { who: "me", kind: "visit", verdict: v.verdict ?? 3, at: v.visitDate }); }
  for (const i of myItems) { const p = listPlace(i.placeKey, i.place); if (p) index.add(p, { who: "me", kind: "list", list: i.list.name, at: i.createdAt }); }
  for (const v of theirVisits) { const p = visitPlace(v); if (p) index.add(p, { who: v.userId, kind: "visit", verdict: v.verdict ?? 3, at: v.visitDate }); }
  for (const i of theirItems) { const p = listPlace(i.placeKey, i.place); if (p) index.add(p, { who: i.list.userId, kind: "list", at: i.createdAt }); }

  const bothWant: { place: MatchPlace; friends: Person[]; list: string; at: Date }[] = [];
  const bothBeen: { place: MatchPlace; mine: number; friends: (Person & { verdict: number })[]; at: Date }[] = [];
  for (const g of index.groups) {
    const mine = g.items.filter((e) => e.who === "me");
    if (mine.length === 0) continue;
    const myVisit = mine.find((e) => e.kind === "visit") as { verdict: number; at: Date } | undefined;
    const myList = mine.find((e) => e.kind === "list") as { list: string; at: Date } | undefined;
    const others = new Map<string, Entry[]>();
    for (const e of g.items) if (e.who !== "me") others.set(e.who, [...(others.get(e.who) ?? []), e]);
    if (!myVisit && myList) {
      // Both saved it, and neither of you has been yet.
      const want = [...others.entries()].filter(([, es]) => es.some((e) => e.kind === "list") && !es.some((e) => e.kind === "visit"));
      if (want.length) {
        const at = new Date(Math.max(myList.at.getTime(), ...want.flatMap(([, es]) => es.map((e) => e.at.getTime()))));
        bothWant.push({ place: g.place, friends: want.map(([id]) => friends.get(id)!).filter(Boolean), list: myList.list, at });
      }
    }
    if (myVisit) {
      const been = [...others.entries()]
        .map(([id, es]) => ({ id, v: es.filter((e) => e.kind === "visit").sort((a, b) => b.at.getTime() - a.at.getTime())[0] as { verdict: number; at: Date } | undefined }))
        .filter((x) => x.v);
      if (been.length) {
        const at = new Date(Math.max(myVisit.at.getTime(), ...been.map((x) => x.v!.at.getTime())));
        bothBeen.push({ place: g.place, mine: myVisit.verdict, friends: been.map((x) => ({ ...friends.get(x.id)!, verdict: x.v!.verdict })), at });
      }
    }
  }
  bothWant.sort((a, b) => b.friends.length - a.friends.length || b.at.getTime() - a.at.getTime());
  // Places you both loved first, then the most recent.
  const love = (x: (typeof bothBeen)[number]) => (x.mine >= 4 ? 1 : 0) + x.friends.filter((f) => f.verdict >= 4).length;
  bothBeen.sort((a, b) => love(b) - love(a) || b.at.getTime() - a.at.getTime());
  res.json({
    bothWant: bothWant.slice(0, 30).map(({ at, ...x }) => ({ ...x, updatedAt: at })),
    bothBeen: bothBeen.slice(0, 30).map(({ at, ...x }) => ({ ...x, updatedAt: at })),
  });
});

const cityQuery = z.object({
  city: z.string().trim().min(1).max(100),
  country: z.string().trim().max(3).optional(),
});

/** Friends' favourites in one city: every place a friend rated "Would go back" or "Obsessed" the last time they went. */
export async function cityFavourites(userId: string, city: string, country?: string) {
  const q = { data: { city, country } };
  const friends = await sharingFriends(userId);
  const ids = [...friends.keys()];
  if (ids.length === 0) return { city, places: [], friends: 0 };
  const visits = await prisma.visitEntry.findMany({
    where: {
      userId: { in: ids },
      verdict: { not: null },
      justMe: false, ...NOT_REPORTED,
      NOT: sealedFor(userId),
      city: { equals: q.data.city, mode: "insensitive" },
      ...(q.data.country ? { OR: [{ country: { equals: q.data.country, mode: "insensitive" } }, { country: null }] } : {}),
    },
    select: { ...visitSelect, ...saidSelect },
    orderBy: latestFirst,
    take: 5000,
  });
  const index = new PlaceIndex<{ who: string; verdict: number; at: Date; note: string | null }>();
  for (const v of stillLoved(visits)) {
    const p = visitPlace(v);
    if (p) index.add(p, { who: v.userId, verdict: v.verdict ?? 4, at: v.visitDate, note: v.note });
  }
  const places = index.groups.map((g) => {
    const byFriend = new Map<string, { who: string; verdict: number; at: Date; note: string | null }>();
    for (const e of g.items) {
      // Latest first, so the first is what they think now.
      if (!byFriend.has(e.who)) byFriend.set(e.who, e);
    }
    const fs = [...byFriend.values()].sort((a, b) => b.verdict - a.verdict || b.at.getTime() - a.at.getTime());
    const note = fs.find((f) => f.note && f.note.trim().length > 0)?.note?.trim().slice(0, 160) ?? null;
    return {
      place: g.place,
      friends: fs.map((f) => ({ ...friends.get(f.who)!, verdict: f.verdict })),
      best: fs[0]?.verdict ?? 4,
      note,
      at: fs[0]?.at ?? new Date(0),
    };
  });
  places.sort((a, b) => b.friends.length - a.friends.length || b.best - a.best || b.at.getTime() - a.at.getTime());
  return {
    city: q.data.city,
    friends: new Set(places.flatMap((p) => p.friends.map((f) => f.id))).size,
    places: places.slice(0, 60).map(({ at, ...p }) => ({ ...p, lastVisit: at })),
  };
}

friendMatchesRouter.get("/friends/city", requireAuth, async (req, res) => {
  const q = cityQuery.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Which city?" });
  res.json(await cityFavourites(me(req).userId, q.data.city, q.data.country));
});

/**
 * N18 Trip mode: one plan for a city. Friends who've been (their favourites, as /friends/city) and the big lists
 * (lib/guide.ts). The app adds your own hit list for the city and keeps the whole plan on the phone for offline use.
 */
friendMatchesRouter.get("/trip", requireAuth, async (req, res) => {
  const q = cityQuery.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Which city?" });
  const fav = await cityFavourites(me(req).userId, q.data.city, q.data.country);
  const guides = guideFor(q.data.city).slice(0, 45).map((g) => ({ name: g.name, kind: g.kind, line: g.line, source: g.source, url: g.url }));
  res.set("Cache-Control", "private, no-store").json({ city: q.data.city, friendCount: fav.friends, friends: fav.places, guides });
});

const nearbyQuery = z.object({
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  km: z.coerce.number().min(0.2).max(5).optional(),
});

/**
 * N21 "Been there?": spots friends logged near you that you haven't logged yourself, closest first, so one tap on a
 * verdict fills in your Passport. Any verdict counts (a friend's "Not again" is still a place you might have been).
 */
friendMatchesRouter.get("/friends/nearby", requireAuth, async (req, res) => {
  const q = nearbyQuery.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Where are you?" });
  const userId = me(req).userId;
  const { lat, lng } = q.data;
  const km = q.data.km ?? 1.5;
  const friends = await sharingFriends(userId);
  const ids = [...friends.keys()];
  if (ids.length === 0) return res.json({ places: [] });
  const dLat = km / 111, dLng = km / (111 * Math.max(0.2, Math.cos((lat * Math.PI) / 180)));
  const box = { lat: { gte: lat - dLat, lte: lat + dLat }, lng: { gte: lng - dLng, lte: lng + dLng } };
  const [theirs, mine] = await Promise.all([
    prisma.visitEntry.findMany({ where: { userId: { in: ids }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId), ...box }, select: visitSelect, orderBy: { visitDate: "desc" }, take: 1500 }),
    prisma.visitEntry.findMany({ where: { userId, ...box }, select: visitSelect, take: 1500 }),
  ]);
  const minePlaces = new PlaceIndex<true>();
  for (const v of mine) { const p = visitPlace(v); if (p) minePlaces.add(p, true); }
  const index = new PlaceIndex<{ who: string; verdict: number; at: Date }>();
  for (const v of theirs) {
    const p = visitPlace(v);
    if (p && minePlaces.find(p) === undefined) index.add(p, { who: v.userId, verdict: v.verdict ?? 3, at: v.visitDate });
  }
  const here = { lat, lng };
  const places = index.groups.map((g) => {
    const byFriend = new Map<string, { who: string; verdict: number; at: Date }>();
    for (const e of g.items) if (!byFriend.has(e.who)) byFriend.set(e.who, e);
    const fs = [...byFriend.values()].sort((a, b) => b.verdict - a.verdict);
    return {
      place: g.place,
      friends: fs.map((f) => ({ ...friends.get(f.who)!, verdict: f.verdict })),
      best: fs[0]?.verdict ?? 3,
      distanceM: Math.round(metres(here, g.place)),
    };
  }).filter((p) => p.distanceM <= km * 1000);
  places.sort((a, b) => a.distanceM - b.distanceM);
  res.set("Cache-Control", "private, no-store").json({ places: places.slice(0, 20) });
});

const togetherBody = z.object({
  friendIds: z.array(z.string().min(1).max(40)).min(1).max(8),
  kind: z.enum(["restaurant", "coffee", "bar"]).optional(),
  lat: z.number().min(-90).max(90).optional(),
  lng: z.number().min(-180).max(180).optional(),
  city: z.string().trim().min(1).max(100).optional(),
});

/**
 * "Where should we go?": pick friends, get a few places that suit all of you (lib/together.ts). Only friends who
 * share their visits count; anyone else picked is left out. Nothing is stored and nothing is sent to them.
 */
friendMatchesRouter.post("/friends/together", requireAuth, async (req, res) => {
  const body = togetherBody.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Pick up to eight friends." });
  const userId = me(req).userId;
  const friends = await sharingFriends(userId);
  const ids = [...new Set(body.data.friendIds)].filter((id) => friends.has(id));
  if (ids.length === 0) return res.status(400).json({ error: "Those friends don't share their spots yet." });
  const all = [userId, ...ids];
  const yes = await saidYes(userId);
  const [visits, items, self] = await Promise.all([
    prisma.visitEntry.findMany({ where: { verdict: { not: null }, OR: [{ userId }, { userId: { in: ids }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId) }] }, select: visitSelect, orderBy: { visitDate: "desc" }, take: 20_000 }),
    prisma.placeListItem.findMany({ where: { list: { OR: [{ userId }, { userId: { in: ids }, ...comparable({ id: userId, yes }) }] } }, select: { placeKey: true, place: true, list: { select: { userId: true, shared: true, clientKey: true, members: { where: { userId }, select: { userId: true } } } } }, take: 10_000 }),
    prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } }),
  ]);
  // A list only compared, not open to them: what's on it counts just where they saved the place too.
  const mine = new PlaceIndex<true>();
  for (const i of items) if (i.list.userId === userId) { const p = listPlace(i.placeKey, i.place); if (p) mine.add(p, true); }
  const open = (l: (typeof items)[number]["list"]) => l.userId === userId || (l.clientKey !== "hit-list" && (l.shared || l.members.length > 0));
  const people: TogetherPerson[] = all.map((id) => ({
    id,
    name: id === userId ? self?.displayName ?? "You" : friends.get(id)!.name,
    visits: visits.filter((v) => v.userId === id).flatMap((v) => {
      const p = visitPlace(v);
      return p && v.verdict != null ? [{ place: p, verdict: v.verdict, visitDate: v.visitDate }] : [];
    }),
    saves: items.filter((i) => i.list.userId === id).flatMap((i) => {
      const p = listPlace(i.placeKey, i.place);
      return p && (open(i.list) || mine.find(p) !== undefined) ? [p] : [];
    }),
  }));
  const { kind, lat, lng, city } = body.data;
  const picks = pickTogether(people, userId, { lang: langFrom(req.get("accept-language")), kind, city, here: lat != null && lng != null ? { lat, lng } : undefined });
  res.json({
    friends: ids.map((id) => friends.get(id)!),
    picks: picks.map((p) => ({
      place: p.place,
      why: p.why,
      wants: p.wants.map((id) => (id === userId ? "me" : id)),
      loved: p.loved.map((l) => ({ ...l, id: l.id === userId ? "me" : l.id })),
      been: p.been,
    })),
  });
});
