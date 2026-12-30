import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { nowFriends } from "./waitingNames.js";

/**
 * Everyone this person has blocked or been blocked by, and everyone who's banned. Neither side sees the other anywhere.
 * Someone banned sees nobody they know either: a ban is often for what somebody did with what they could see.
 */
export async function blockedIds(userId: string) {
  const [rows, banned] = await Promise.all([
    prisma.blockedUser.findMany({ where: { OR: [{ blockerId: userId }, { blockedId: userId }] } }),
    prisma.user.findMany({ where: { bannedAt: { not: null } }, select: { id: true } }),
  ]);
  const out = new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)));
  for (const b of banned) if (b.id !== userId) out.add(b.id);
  if (banned.some((b) => b.id === userId)) for (const id of await everyoneTheyKnow(userId)) out.add(id);
  return out;
}

async function everyoneTheyKnow(id: string): Promise<string[]> {
  const [friends, follows, tables, crews] = await Promise.all([
    prisma.friendship.findMany({ where: { OR: [{ requesterId: id }, { addresseeId: id }] }, select: { requesterId: true, addresseeId: true } }),
    prisma.follow.findMany({ where: { OR: [{ followerId: id }, { followeeId: id }] }, select: { followerId: true, followeeId: true } }),
    prisma.outingMember.findMany({ where: { outing: { members: { some: { userId: id } } } }, select: { userId: true } }),
    prisma.crewMember.findMany({ where: { crew: { members: { some: { userId: id } } } }, select: { userId: true } }),
  ]);
  const all = [...friends.flatMap((f) => [f.requesterId, f.addresseeId]), ...follows.flatMap((f) => [f.followerId, f.followeeId]), ...tables.map((m) => m.userId), ...crews.map((m) => m.userId)];
  return all.filter((x): x is string => !!x && x !== id);
}

/** Friends this person has muted: out of their feed, and their alerts stop. The muted person isn't told. */
export async function mutedIds(userId: string): Promise<Set<string>> {
  const rows = await prisma.friendMute.findMany({ where: { userId }, select: { mutedId: true } });
  return new Set(rows.map((r) => r.mutedId));
}

/**
 * Idempotent: a double tap (two requests at once) ends with one accepted friendship, not a unique-constraint error.
 * True when this made them friends (they weren't already), so the other side is told once.
 */
export async function befriend(a: string, b: string): Promise<boolean> {
  const made = await joinPair(a, b);
  // Friends follow each other, so any one-way following between them is spent (lib/follows.ts).
  await prisma.follow.deleteMany({ where: { OR: [{ followerId: a, followeeId: b }, { followerId: b, followeeId: a }] } });
  if (made) await nowFriends(a, b);
  return made;
}

async function joinPair(a: string, b: string): Promise<boolean> {
  const pair = { OR: [{ requesterId: a, addresseeId: b }, { requesterId: b, addresseeId: a }] };
  try {
    return await oneAtATime(a, b, async (db) => {
      const accepted = await db.friendship.findFirst({ where: { ...pair, status: "accepted" }, select: { id: true } });
      const asked = await db.friendship.findFirst({ where: { ...pair, status: "pending" }, select: { id: true } });
      if (accepted) {
        // Asked the other way round at the same moment: they're friends, so there's nothing left to answer.
        if (asked) await db.friendship.deleteMany({ where: { ...pair, status: "pending" } });
        return false;
      }
      if (asked) await db.friendship.update({ where: { id: asked.id }, data: { status: "accepted" } });
      else await db.friendship.create({ data: { requesterId: a, addresseeId: b, status: "accepted" } });
      await db.friendship.deleteMany({ where: { ...pair, status: "pending" } });
      return true;
    });
  } catch (e) {
    if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
    await prisma.friendship.updateMany({ where: pair, data: { status: "accepted" } });
    return false;
  }
}

/** One change at a time between two people (the same lock as lib/follows.ts): a link and a request at once are one friendship. */
export async function oneAtATime<T>(a: string, b: string, work: (db: Prisma.TransactionClient) => Promise<T>): Promise<T> {
  return prisma.$transaction(async (db) => {
    await db.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${[a, b].sort().join(":")}, 0))`;
    return work(db);
  });
}

export type FofStatus = "friend" | "requested" | "incoming" | "none";

/**
 * Where `viewer` stands with each of a friend's friends, from the friendship rows between them. People you could ask
 * come first (then pending, then those already your friends), each group by name.
 */
export function friendsOfFriend<U extends { id: string; displayName: string | null }>(
  viewer: string,
  users: U[],
  rows: { requesterId: string; addresseeId: string; status: string }[],
): { u: U; status: FofStatus }[] {
  const statusOf = (id: string): FofStatus => {
    const r = rows.filter((f) => f.requesterId === id || f.addresseeId === id);
    if (r.some((f) => f.status === "accepted")) return "friend";
    if (r.some((f) => f.status === "pending" && f.requesterId === viewer)) return "requested";
    if (r.some((f) => f.status === "pending" && f.addresseeId === viewer)) return "incoming";
    return "none";
  };
  const rank: Record<FofStatus, number> = { none: 0, incoming: 1, requested: 2, friend: 3 };
  return users
    .map((u) => ({ u, status: statusOf(u.id) }))
    .sort((a, b) => rank[a.status] - rank[b.status] || (a.u.displayName ?? "").localeCompare(b.u.displayName ?? ""));
}

/**
 * True when `viewer` can see `owner` through a shared friend with a public account, so a friend's friends
 * list can show photos. Blocks are checked by the caller.
 */
export async function seesThroughFriend(viewer: string, owner: string): Promise<boolean> {
  const pending = await prisma.friendship.findFirst({
    where: { OR: [{ requesterId: viewer, addresseeId: owner }, { requesterId: owner, addresseeId: viewer }] },
    select: { id: true },
  });
  if (pending) return true;   // a request either way: you should see who's asking
  const mine = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: viewer }, { addresseeId: viewer }] },
    select: { requesterId: true, addresseeId: true },
  });
  const myFriends = mine.map((f) => (f.requesterId === viewer ? f.addresseeId : f.requesterId));
  if (myFriends.length === 0) return false;
  const bridge = await prisma.friendship.findFirst({
    where: {
      status: "accepted",
      OR: [
        { requesterId: owner, addresseeId: { in: myFriends }, addressee: { publicProfile: true } },
        { addresseeId: owner, requesterId: { in: myFriends }, requester: { publicProfile: true } },
      ],
    },
    select: { id: true },
  });
  return Boolean(bridge);
}
