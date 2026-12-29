import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";

/** Everyone this person has blocked or been blocked by. Neither side sees the other anywhere. */
export async function blockedIds(userId: string) {
  const rows = await prisma.blockedUser.findMany({
    where: { OR: [{ blockerId: userId }, { blockedId: userId }] },
  });
  return new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)));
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
  return made;
}

async function joinPair(a: string, b: string): Promise<boolean> {
  const pair = { OR: [{ requesterId: a, addresseeId: b }, { requesterId: b, addresseeId: a }] };
  const updated = await prisma.friendship.updateMany({ where: { ...pair, status: "pending" }, data: { status: "accepted" } });
  if (updated.count > 0) return true;
  if (await prisma.friendship.findFirst({ where: { ...pair, status: "accepted" }, select: { id: true } })) return false;
  try {
    await prisma.friendship.create({ data: { requesterId: a, addresseeId: b, status: "accepted" } });
    return true;
  } catch (e) {
    if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
    await prisma.friendship.updateMany({ where: pair, data: { status: "accepted" } });
    return false;
  }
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
