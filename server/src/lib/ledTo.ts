import type { VisitEntry } from "@prisma/client";
import { prisma } from "../prisma.js";
import { spotKey } from "./friendStats.js";
import { pushToUser } from "./push.js";
import { firstOf, pushText, type Lang } from "./pushText.js";
import { blockedIds } from "./social.js";

/**
 * "Because of you": a friend opened your take on a spot, went for the first time, and loved it. Only ever from that
 * trail (they opened it, then they went), never a guess from two people liking the same place.
 */
const KEEP_MS = 180 * 86_400_000;
/** Long enough to be tagged on it, or for them to turn on Just me, before anyone's told. */
export const TELL_AFTER_MS = 15 * 60_000;

/** They opened a friend's take. The first time counts: looking again after going doesn't make it your doing. */
export async function noteTakeSeen(viewerId: string, visit: VisitEntry) {
  if ((visit.verdict ?? 0) < 4) return;
  await prisma.takeSeen.createMany({ data: [{ viewerId, ownerId: visit.userId, spot: spotKey(visit) }], skipDuplicates: true });
}

/** After a visit is saved: whose takes led there. Also takes the credit back when it's no longer a loved, open visit. */
export async function creditTakes(visit: VisitEntry) {
  const spot = spotKey(visit);
  if ((visit.verdict ?? 0) < 4 || visit.justMe) {
    await prisma.ledTo.deleteMany({ where: { visitId: visit.id } });
    return;
  }
  // Moved to another spot: that one's credit goes.
  await prisma.ledTo.deleteMany({ where: { visitId: visit.id, spot: { not: spot } } });
  const seen = await prisma.takeSeen.findMany({ where: { viewerId: visit.userId, spot } });
  // A visit's day has no time of its own, so the day they opened it counts. Logging an old visit later doesn't.
  const led = seen.filter((s) => s.at < visit.createdAt && s.at.getTime() - 86_400_000 < visit.visitDate.getTime());
  if (!led.length) return;
  const mine = await prisma.visitEntry.findMany({
    where: { userId: visit.userId, id: { not: visit.id }, verdict: { not: null }, city: visit.city },
    select: { applePlaceId: true, customName: true, city: true, customArea: true },
  });
  if (mine.some((v) => spotKey(v) === spot)) return;   // they'd been already
  await prisma.ledTo.createMany({ data: led.map((s) => ({ ownerId: s.ownerId, friendId: visit.userId, spot, visitId: visit.id })), skipDuplicates: true });
}

/** Still true, and still theirs to know: friends, sharing, no block, and not a visit they were at themselves. */
async function stillLed(l: { ownerId: string; friendId: string; spot: string; visitId: string }) {
  const [visit, friend, link, blocked, owners] = await Promise.all([
    prisma.visitEntry.findUnique({ where: { id: l.visitId }, include: { outing: { select: { members: { select: { userId: true } } } } } }),
    prisma.user.findUnique({ where: { id: l.friendId }, select: { displayName: true, shareVisits: true, bannedAt: true } }),
    prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: l.ownerId, addresseeId: l.friendId }, { requesterId: l.friendId, addresseeId: l.ownerId }] },
      select: { id: true },
    }),
    blockedIds(l.ownerId),
    prisma.visitEntry.findMany({
      where: { userId: l.ownerId, verdict: { gte: 4 }, justMe: false },
      select: { applePlaceId: true, customName: true, city: true, customArea: true },
    }),
  ]);
  if (!visit || (visit.verdict ?? 0) < 4 || visit.justMe || spotKey(visit) !== l.spot) return null;
  if (!friend?.shareVisits || friend.bannedAt || !link || blocked.has(l.friendId)) return null;
  if (visit.outing?.members.some((m) => m.userId === l.ownerId)) return null;
  if (!owners.some((v) => spotKey(v) === l.spot)) return null;
  return { visit, friend };
}

/** Tells people about the new ones. Each is told once; one that stopped being true is dropped instead. */
export async function tellLed(now = Date.now(), push = pushToUser): Promise<number> {
  const due = await prisma.ledTo.findMany({ where: { toldAt: null, createdAt: { lte: new Date(now - TELL_AFTER_MS) } }, orderBy: { createdAt: "asc" }, take: 200 });
  let told = 0;
  for (const l of due) {
    const key = { ownerId_friendId_spot: { ownerId: l.ownerId, friendId: l.friendId, spot: l.spot } };
    const ok = await stillLed(l);
    if (!ok) { await prisma.ledTo.deleteMany({ where: { ownerId: l.ownerId, friendId: l.friendId, spot: l.spot } }); continue; }
    await prisma.ledTo.update({ where: key, data: { toldAt: new Date(now) } });
    told++;
    void push(l.ownerId, (lang: Lang) => pushText.because(firstOf(ok.friend.displayName, lang), ok.visit.customName ?? "", lang),
      { thread: "because", kind: "because", collapseId: `because-${l.visitId}`, data: { visitId: l.visitId, userId: l.friendId }, from: l.friendId, photoOf: l.visitId }).catch(() => undefined);
  }
  await prisma.takeSeen.deleteMany({ where: { at: { lt: new Date(now - KEEP_MS) } } });
  return told;
}

/** The ones they've been told about and can still see. */
const told = (ownerId: string, blocked: string[]) => ({
  ownerId, toldAt: { not: null }, friendId: { notIn: blocked },
  friend: { shareVisits: true, bannedAt: null, OR: [
    { friendRequestsSent: { some: { addresseeId: ownerId, status: "accepted" as const } } },
    { friendRequestsReceived: { some: { requesterId: ownerId, status: "accepted" as const } } },
  ] },
  visit: { justMe: false, verdict: { gte: 4 } },
});

export async function ledCount(ownerId: string): Promise<number> {
  return prisma.ledTo.count({ where: told(ownerId, [...(await blockedIds(ownerId))]) });
}
export async function ledList(ownerId: string, take = 50, before?: Date) {
  const where = told(ownerId, [...(await blockedIds(ownerId))]);
  return prisma.ledTo.findMany({
    where: { ...where, ...(before ? { toldAt: { lt: before } } : {}) }, orderBy: { toldAt: "desc" }, take,
    include: { visit: true, friend: { select: { id: true, displayName: true, avatarAt: true, username: true } } },
  });
}

export function startLedTo() {
  setInterval(() => { tellLed().catch((e) => console.warn("Because of you failed:", (e as Error).message)); }, 5 * 60_000).unref();
}
