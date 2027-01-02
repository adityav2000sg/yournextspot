import type { Prisma } from "@prisma/client";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { blockedIds } from "./social.js";
import { nowFriends } from "./waitingNames.js";

/**
 * Accounts that work the way Instagram's do. You follow people: a public account at once, a private one when they say
 * yes. Two people who follow each other are friends, and that is kept as a Friendship, so tagging, bills, crews, the
 * leaderboard and every older app go on reading friends exactly as they did. A Follow row is only ever one way.
 *
 * Someone who hasn't chosen public or private (User.account null: an older app, or "Not now") keeps the old promise:
 * only friends see their visits, and asking them is a friend request that joins both of you when they say yes.
 */
export type Account = "public" | "private" | null;
export const asAccount = (a: string | null | undefined): Account => (a === "public" || a === "private" ? a : null);

/** How close a viewer is to someone. Friends see the day, company and spend (if shared); the rest see the month. */
export type Closeness = "self" | "friend" | "follower" | "anyone" | "none";
export type FollowState = "none" | "requested" | "following";
export type Relation = { youFollow: FollowState; followsYou: FollowState; friends: boolean };

type Db = Prisma.TransactionClient;
const between = (a: string, b: string) => ({ OR: [{ requesterId: a, addresseeId: b }, { requesterId: b, addresseeId: a }] });
const eitherWay = (a: string, b: string) => ({ OR: [{ followerId: a, followeeId: b }, { followerId: b, followeeId: a }] });

/** One change at a time between two people: a double tap, or both tapping Follow at once, can't leave two answers. */
async function pairLocked<T>(a: string, b: string, work: (db: Db) => Promise<T>): Promise<T> {
  return prisma.$transaction(async (db) => {
    await db.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${[a, b].sort().join(":")}, 0))`;
    return work(db);
  });
}

async function makeFriends(db: Db, a: string, b: string) {
  await db.friendship.deleteMany({ where: between(a, b) });
  await db.friendship.create({ data: { requesterId: a, addresseeId: b, status: "accepted" } });
  await db.follow.deleteMany({ where: eitherWay(a, b) });
}

/** `from` now follows `to`. True when that makes them friends. */
async function connect(db: Db, from: string, to: string): Promise<boolean> {
  const back = await db.follow.findUnique({ where: { followerId_followeeId: { followerId: to, followeeId: from } } });
  if (back?.status === "accepted") { await makeFriends(db, from, to); return true; }
  await db.follow.upsert({
    where: { followerId_followeeId: { followerId: from, followeeId: to } },
    create: { followerId: from, followeeId: to, status: "accepted" }, update: { status: "accepted" },
  });
  return false;
}

export async function relations(viewer: string, ids: string[]): Promise<Map<string, Relation>> {
  const out = new Map<string, Relation>(ids.map((id) => [id, { youFollow: "none", followsYou: "none", friends: false }]));
  if (!ids.length) return out;
  const [friendships, follows] = await Promise.all([
    prisma.friendship.findMany({ where: { OR: [{ requesterId: viewer, addresseeId: { in: ids } }, { addresseeId: viewer, requesterId: { in: ids } }] } }),
    prisma.follow.findMany({ where: { OR: [{ followerId: viewer, followeeId: { in: ids } }, { followeeId: viewer, followerId: { in: ids } }] } }),
  ]);
  for (const f of follows) {
    const mine = f.followerId === viewer, r = out.get(mine ? f.followeeId : f.followerId);
    if (r) r[mine ? "youFollow" : "followsYou"] = f.status === "accepted" ? "following" : "requested";
  }
  for (const f of friendships) {
    const mine = f.requesterId === viewer, r = out.get(mine ? f.addresseeId : f.requesterId);
    if (!r) continue;
    if (f.status === "accepted") Object.assign(r, { youFollow: "following", followsYou: "following", friends: true });
    else if (r[mine ? "youFollow" : "followsYou"] === "none") r[mine ? "youFollow" : "followsYou"] = "requested";
  }
  return out;
}

export async function relation(viewer: string, other: string): Promise<Relation> {
  return (await relations(viewer, [other])).get(other)!;
}

/** What `viewer` may see of `owner`. "none" also when either has blocked the other, or the owner is gone or banned. */
export async function closeness(viewer: string, owner: string): Promise<Closeness> {
  if (viewer === owner) return "self";
  const [blocked, both, r] = await Promise.all([
    blockedIds(viewer),
    prisma.user.findMany({ where: { id: { in: [owner, viewer] } }, select: { id: true, account: true, bannedAt: true } }),
    relation(viewer, owner),
  ]);
  const who = both.find((u) => u.id === owner);
  // A ban works both ways: nobody sees them, and they see nobody.
  if (!who || blocked.has(owner) || both.some((u) => u.bannedAt)) return "none";
  if (r.friends) return "friend";
  if (!env.follows) return "none";
  // Going back to not having chosen isn't possible, so an accepted follower always follows a public or private account.
  if (r.youFollow === "following") return "follower";
  return who.account === "public" ? "anyone" : "none";
}

/**
 * Whose photos on a shared visit `viewer` may see, and how close they are: the same people who see them on that person's
 * own page. Sitting at the same table isn't enough, and nobody's are here once they've turned photos or visits off. Yours
 * always are. Someone who hasn't chosen public or private (account null) was told "The friends you were with can see
 * these photos", and photos never turned on look like photos turned off there: their friends go on seeing them.
 */
export async function photosSeen(viewer: string, owners: string[]): Promise<Map<string, Closeness>> {
  const open = await prisma.user.findMany({ where: { id: { in: owners }, OR: [{ id: viewer }, { shareVisits: true, OR: [{ sharePhotos: true }, { account: null }] }] }, select: { id: true } });
  const near = await Promise.all(open.map(async (u) => [u.id, await closeness(viewer, u.id)] as const));
  return new Map(near.filter(([, n]) => n !== "none"));
}

/**
 * Were you both on the shared visit this one belongs to, and did its owner's app say the whole table sees it? Then its
 * photos are yours to see however the two of you know each other. Being asked and not having answered yet counts.
 */
export async function sharesTable(viewer: string, owner: string, visitId: string): Promise<boolean> {
  const at = { in: ["invited", "joined"] satisfies ("invited" | "joined")[] };
  return !!(await prisma.visitEntry.findFirst({
    where: { id: visitId, userId: owner, justMe: false, openTable: true, AND: [
      { outing: { members: { some: { userId: viewer, status: at } } } }, { outing: { members: { some: { userId: owner, status: "joined" } } } },
    ] }, select: { id: true },
  }));
}

/** Friends and one-way followers (or the people they follow), newest first. */
export async function followerIds(id: string): Promise<string[]> { return people(id, "followers"); }
export async function followingIds(id: string): Promise<string[]> { return people(id, "following"); }
async function people(id: string, side: "followers" | "following"): Promise<string[]> {
  const [friends, follows] = await Promise.all([
    prisma.friendship.findMany({ where: { status: "accepted", OR: [{ requesterId: id }, { addresseeId: id }] }, select: { requesterId: true, addresseeId: true, createdAt: true } }),
    prisma.follow.findMany({ where: { status: "accepted", ...(side === "followers" ? { followeeId: id } : { followerId: id }) } }),
  ]);
  const all = [
    ...friends.map((f) => ({ id: f.requesterId === id ? f.addresseeId : f.requesterId, at: f.createdAt })),
    ...follows.map((f) => ({ id: side === "followers" ? f.followerId : f.followeeId, at: f.createdAt })),
  ].sort((a, b) => b.at.getTime() - a.at.getTime());
  return [...new Set(all.map((p) => p.id))];
}

export type FollowResult = "following" | "requested" | "friends";

/**
 * Follow someone who has chosen public or private. `news` is false when nothing changed (a second tap), so they're
 * told once.
 */
export async function follow(viewer: string, other: string): Promise<{ status: FollowResult; news: boolean }> {
  const done = await pairLocked<{ status: FollowResult; news: boolean }>(viewer, other, async (db) => {
    if (await db.friendship.findFirst({ where: { ...between(viewer, other), status: "accepted" } })) return { status: "friends", news: false };
    const key = { followerId_followeeId: { followerId: viewer, followeeId: other } };
    const [had, target] = await Promise.all([db.follow.findUnique({ where: key }), db.user.findUniqueOrThrow({ where: { id: other }, select: { account: true } })]);
    if (had?.status === "accepted") return { status: "following", news: false };
    // They'd asked to be friends (an older app, or before choosing): this is the yes.
    if (await db.friendship.findFirst({ where: { requesterId: other, addresseeId: viewer, status: "pending" } })) {
      await makeFriends(db, other, viewer);
      return { status: "friends", news: true };
    }
    if (target.account === "public") {
      // An old friend request of yours is answered by this too.
      await db.friendship.deleteMany({ where: { requesterId: viewer, addresseeId: other, status: "pending" } });
      return { status: (await connect(db, viewer, other)) ? "friends" : "following", news: true };
    }
    if (had || (await db.friendship.findFirst({ where: { requesterId: viewer, addresseeId: other, status: "pending" } }))) return { status: "requested", news: false };
    await db.follow.create({ data: { followerId: viewer, followeeId: other, status: "pending" } });
    return { status: "requested", news: true };
  });
  if (done.news && done.status === "friends") await nowFriends(viewer, other);
  return done;
}

/**
 * Ends one direction only: `from` stops following `to` (unfollow, take back a request, remove a follower, say no).
 * Between friends the other direction stays, unless that person hasn't chosen an account: they were only ever told
 * about friends, and couldn't see or remove a follower, so then both end.
 */
export async function endFollow(from: string, to: string): Promise<void> {
  await pairLocked(from, to, async (db) => {
    await db.follow.deleteMany({ where: { followerId: from, followeeId: to } });
    await db.friendship.deleteMany({ where: { requesterId: from, addresseeId: to, status: "pending" } });
    const ended = await db.friendship.deleteMany({ where: { ...between(from, to), status: "accepted" } });
    if (ended.count === 0) return;
    const stillFollowed = await db.user.findUnique({ where: { id: from }, select: { account: true } });
    if (stillFollowed?.account) await db.follow.create({ data: { followerId: to, followeeId: from, status: "accepted" } });
  });
}

/** Yes to a request. An old friend request joins both, as it said it would. Null: no longer open. */
export async function acceptFollower(me: string, from: string): Promise<FollowResult | null> {
  const done = await pairLocked<FollowResult | null>(me, from, async (db) => {
    if (await db.friendship.findFirst({ where: { requesterId: from, addresseeId: me, status: "pending" } })) {
      await makeFriends(db, from, me);
      return "friends";
    }
    const asked = await db.follow.findUnique({ where: { followerId_followeeId: { followerId: from, followeeId: me } } });
    if (asked?.status !== "pending") return null;
    return (await connect(db, from, me)) ? "friends" : "following";
  });
  if (done === "friends") await nowFriends(me, from);
  return done;
}

/** Everyone waiting for a yes, newest first: follow requests, and friend requests from before. */
export async function requestIds(me: string): Promise<{ id: string; at: Date }[]> {
  const [a, b] = await Promise.all([
    prisma.follow.findMany({ where: { followeeId: me, status: "pending" }, select: { followerId: true, createdAt: true } }),
    prisma.friendship.findMany({ where: { addresseeId: me, status: "pending" }, select: { requesterId: true, createdAt: true } }),
  ]);
  return [...a.map((r) => ({ id: r.followerId, at: r.createdAt })), ...b.map((r) => ({ id: r.requesterId, at: r.createdAt }))]
    .sort((x, y) => y.at.getTime() - x.at.getTime());
}

/**
 * Going public says yes to everyone waiting, as on Instagram. One way only: the person going public agreed to be
 * seen, not to follow anyone. Returns who was let in.
 */
export async function acceptEveryone(me: string): Promise<string[]> {
  const waiting = await requestIds(me), blocked = await blockedIds(me), let_in: string[] = [];
  for (const { id } of waiting) {
    if (blocked.has(id)) continue;
    const ok = await pairLocked(me, id, async (db) => {
      const old = await db.friendship.deleteMany({ where: { requesterId: id, addresseeId: me, status: "pending" } });
      const asked = await db.follow.findUnique({ where: { followerId_followeeId: { followerId: id, followeeId: me } } });
      if (!old.count && asked?.status !== "pending") return false;   // taken back meanwhile
      return (await connect(db, id, me)) ? "friends" as const : "following" as const;
    });
    if (ok) let_in.push(id);
    if (ok === "friends") await nowFriends(me, id);
  }
  return let_in;
}

/** Friends through an older path (a code, an invite link, a friend request), or no longer anything: no one-way rows left. */
export async function clearFollows(a: string, b: string) {
  await prisma.follow.deleteMany({ where: eitherWay(a, b) });
}

/** What people who aren't friends see in place of a date: "2026-12". */
export const monthOf = (d: Date) => d.toISOString().slice(0, 7);
