import { prisma } from "../prisma.js";
import { listPlace, visitPlace, visitSelect } from "../routes/friendMatches.js";
import { spotKey } from "./friendStats.js";
import { PlaceIndex, metres, type MatchPlace } from "./placeMatch.js";
import { hasPush, pushToUser, quietFor } from "./push.js";
import { firstOf, pushText, type Lang } from "./pushText.js";
import { blockedIds, mutedIds } from "./social.js";

/**
 * "Sara went to Kiln" (on your hit list) and "Sara is obsessed with Kiln" (in your city, and you haven't been), soon
 * after she logs it. Phones made these two themselves until 1.3.6, hours late, so only phones that say they've stopped
 * get them here (PushToken.friendNewsSince).
 *
 * One a day at most, never at night (it waits for the morning), and one alert for everything a friend logs in a go.
 */
const MIN = 60_000, HOUR = 60 * MIN;
/** Long enough for the photos to arrive, a friend to be tagged, or "Just me" to be switched on. */
export const SETTLE_MS = 15 * MIN;
/** Still logging: wait for the last one, but not for ever. */
const SETTLE_MOST_MS = 45 * MIN;
/** A visit logged at 10pm is still news at 8am. Later than this it isn't. */
const FRESH_MS = 20 * HOUR;
const ONE_A_DAY_MS = 20 * HOUR;
/** Typing in old visits isn't news. */
const RECENT_VISIT_MS = 48 * HOUR;
const NEAR_METRES = 50_000;
export const HIT_LIST = "hit-list";

const visitNews = { ...visitSelect, createdAt: true, user: { select: { displayName: true } }, outing: { select: { members: { select: { userId: true } } } } } as const;

async function recentVisits(now: number) {
  const rows = await prisma.visitEntry.findMany({
    where: {
      createdAt: { gt: new Date(now - FRESH_MS), lte: new Date(now) }, visitDate: { gt: new Date(now - FRESH_MS - RECENT_VISIT_MS) },
      verdict: { not: null }, justMe: false, customName: { not: null },
      user: { shareVisits: true, bannedAt: null }, reports: { none: { status: "open", commentId: null } },
    },
    select: visitNews, orderBy: { createdAt: "desc" }, take: 2000,
  });
  const by = new Map<string, typeof rows>();
  for (const v of rows) by.set(v.userId, [...(by.get(v.userId) ?? []), v]);
  for (const [author, vs] of by) {
    const settled = vs.filter((v) => v.createdAt.getTime() <= now - SETTLE_MS && v.createdAt.getTime() - v.visitDate.getTime() < RECENT_VISIT_MS);
    const busy = settled.length < vs.length && vs.every((v) => v.createdAt.getTime() > now - SETTLE_MOST_MS);
    if (busy || !settled.length) by.delete(author); else by.set(author, settled);
  }
  return by;
}
type News = Awaited<ReturnType<typeof recentVisits>> extends Map<string, (infer V)[]> ? V : never;

/** The one worth telling this person about, if any: their hit list first, then what the friend loved near them. */
async function best(viewer: { id: string; homeCity: string | null }, news: News[]) {
  const [mine, wants] = await Promise.all([
    prisma.visitEntry.findMany({ where: { userId: viewer.id, verdict: { not: null } }, select: visitSelect, orderBy: { visitDate: "desc" }, take: 3000 }),
    prisma.placeListItem.findMany({ where: { list: { userId: viewer.id, clientKey: HIT_LIST } }, select: { placeKey: true, place: true }, take: 3000 }),
  ]);
  const been = new PlaceIndex<true>(), wanted = new PlaceIndex<true>(), spots = new Set(mine.map(spotKey));
  for (const v of mine) { const p = visitPlace(v); if (p) been.add(p, true); }
  for (const w of wants) { const p = listPlace(w.placeKey, w.place); if (p) wanted.add(p, true); }

  // Home is where they log most, as in the app; before their first visit, the city they gave.
  const city = (s: string | null) => (s ?? "").trim().toLowerCase();
  const often = new Map<string, number>();
  for (const v of mine) if (city(v.city)) often.set(city(v.city), (often.get(city(v.city)) ?? 0) + 1);
  const home = [...often].sort((a, b) => b[1] - a[1])[0]?.[0] ?? city(viewer.homeCity);
  const here = mine.filter((v) => city(v.city) === home && v.lat != null);
  const near = (p: MatchPlace) => !!home && (city(p.city ?? null) === home || here.some((v) => metres(v, p) < NEAR_METRES));

  const fits = news.flatMap((visit) => {
    const place = visitPlace(visit);
    if (!place || been.find(place) !== undefined || spots.has(spotKey(visit))) return [];
    if (wanted.find(place) !== undefined) return [{ visit, wanted: true }];
    return (visit.verdict ?? 0) >= 4 && near(place) ? [{ visit, wanted: false }] : [];
  });
  return fits.sort((a, b) => Number(b.wanted) - Number(a.wanted) || b.visit.verdict! - a.visit.verdict! || b.visit.createdAt.getTime() - a.visit.createdAt.getTime())[0];
}

/** Everyone who should hear something now. Returns how many alerts went out. */
export async function tellFriendNews(now = Date.now(), push = pushToUser): Promise<number> {
  const by = await recentVisits(now);
  if (!by.size) return 0;
  const authors = [...by.keys()];
  const links = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: { in: authors } }, { addresseeId: { in: authors } }] },
    select: { requesterId: true, addresseeId: true },
  });
  const friendsOf = new Map<string, Set<string>>();
  for (const l of links) for (const [viewer, author] of [[l.requesterId, l.addresseeId], [l.addresseeId, l.requesterId]]) {
    if (by.has(author)) friendsOf.set(viewer, (friendsOf.get(viewer) ?? new Set()).add(author));
  }
  const viewers = await prisma.user.findMany({
    where: { id: { in: [...friendsOf.keys()] }, pushTokens: { some: { friends: true, friendNewsSince: { not: null } } } },
    select: { id: true, homeCity: true, timeZone: true, pushTokens: { where: { friendNewsSince: { not: null } }, select: { friendNewsSince: true } } },
  });
  let sent = 0;
  for (const viewer of viewers) {
    // No zone means we can't tell day from night there.
    if (!viewer.timeZone || quietFor(viewer.timeZone, new Date(now))) continue;
    try { if (await tell(viewer, [...friendsOf.get(viewer.id)!].flatMap((a) => by.get(a)!), now, push)) sent++; }
    catch (e) { console.warn("Friend news failed for one person:", (e as Error).message); }
  }
  await prisma.friendNews.deleteMany({ where: { at: { lt: new Date(now - 7 * 24 * HOUR) } } });
  return sent;
}

type Viewer = { id: string; homeCity: string | null; timeZone: string | null; pushTokens: { friendNewsSince: Date | null }[] };
async function tell(viewer: Viewer, all: News[], now: number, push: typeof pushToUser): Promise<boolean> {
  const since = Math.min(...viewer.pushTokens.map((t) => t.friendNewsSince!.getTime()));
  const [today, done, blocked, muted, opened] = await Promise.all([
    prisma.friendNews.count({ where: { viewerId: viewer.id, sent: true, at: { gt: new Date(now - ONE_A_DAY_MS) } } }),
    prisma.friendNews.findMany({ where: { viewerId: viewer.id, visitId: { in: all.map((v) => v.id) } }, select: { visitId: true } }),
    blockedIds(viewer.id), mutedIds(viewer.id),
    prisma.takeSeen.findMany({ where: { viewerId: viewer.id, ownerId: { in: all.map((v) => v.userId) } }, select: { ownerId: true, spot: true } }),
  ]);
  if (today) return false;
  const told = new Set(done.map((d) => d.visitId)), read = new Set(opened.map((o) => `${o.ownerId} ${o.spot}`));
  const news = all.filter((v) => !told.has(v.id) && v.createdAt.getTime() > since && !blocked.has(v.userId) && !muted.has(v.userId)
    // They were there, or were asked if they were: that has its own alert, and the verdict may still be sealed.
    && !v.outing?.members.some((m) => m.userId === viewer.id)
    // Already opened it in Chili.
    && !read.has(`${v.userId} ${spotKey(v)}`));
  const pick = news.length ? await best(viewer, news) : undefined;
  if (!pick) return false;
  const { visit } = pick;
  // Claimed before it's sent, so two servers at once (a deploy) can't both send it.
  const claimed = await prisma.friendNews.createMany({ data: [{ viewerId: viewer.id, visitId: visit.id, sent: true, at: new Date(now) }], skipDuplicates: true });
  if (!claimed.count) return false;
  // The rest of what this friend logged goes with it.
  const rest = news.filter((v) => v.userId === visit.userId && v.id !== visit.id);
  await prisma.friendNews.createMany({ data: rest.map((v) => ({ viewerId: viewer.id, visitId: v.id, at: new Date(now) })), skipDuplicates: true });
  const day = (at: number | Date) => new Intl.DateTimeFormat("en-CA", { timeZone: viewer.timeZone ?? "UTC" }).format(at);
  const line = pick.wanted ? pushText.wentTo : pushText.lovedIt;
  return push(viewer.id, (l: Lang) => line({
    who: firstOf(visit.user.displayName, l), place: visit.customName!, verdict: visit.verdict!, kind: visit.customCategory ?? "restaurant",
    area: visit.customArea, note: visit.note, yesterday: day(visit.visitDate) === day(now - 24 * HOUR),
  }, l),
    { thread: "friends", kind: "visit", collapseId: `visit-${visit.id}`, data: { visitId: visit.id, userId: visit.userId }, from: visit.userId, photoOf: visit.id, friendNews: true });
}

export function startFriendNews() {
  if (!hasPush) return;
  let busy = false;
  setInterval(() => {
    if (busy) return;
    busy = true;
    tellFriendNews().catch((e) => console.warn("Friend news failed:", (e as Error).message)).finally(() => { busy = false; });
  }, 5 * MIN).unref();
}
