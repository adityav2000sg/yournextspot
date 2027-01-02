import { prisma } from "../prisma.js";
import { isPastVisit } from "./outings.js";
import { pushToUser } from "./push.js";
import { firstOf, pushText } from "./pushText.js";
import { slidingWindow } from "./rateLimit.js";
import { blockedIds, mutedIds } from "./social.js";

/**
 * "Priya added to your visit to Bar Cicheti": a tagged friend's own rating is in, and with it whatever dishes and photos
 * they add. Everyone who'd already rated it hears, once for each friend on each visit, however often that friend edits
 * theirs or leaves and comes back. Not for a visit that was already old when they were tagged: those are linked in bulk.
 */

/** Going through a pile of tags in one evening: the rest are in Activity. */
const pushes = slidingWindow(3, 24 * 3_600_000, "addedTo.pushes");
const nameOf = (place: unknown) => { const n = (place as { name?: unknown } | null)?.name; return typeof n === "string" ? n : ""; };

export async function tellAdded(outingId: string, userId: string): Promise<void> {
  const m = await prisma.outingMember.findUnique({
    where: { outingId_userId: { outingId, userId } },
    include: { user: { select: { displayName: true, bannedAt: true } }, outing: { select: { place: true, visitDate: true, members: { select: { userId: true, status: true } } } } },
  });
  if (!m || m.status !== "joined" || !m.invitedById || m.user.bannedAt || isPastVisit(m.outing.visitDate, m.createdAt.getTime())) return;
  // Two saves at once tell them once.
  const first = await prisma.outingMember.updateMany({ where: { outingId, userId, status: "joined", toldAt: null }, data: { toldAt: new Date() } });
  if (!first.count) return;
  const blocked = await blockedIds(userId);
  for (const o of m.outing.members) {
    if (o.userId === userId || o.status !== "joined" || blocked.has(o.userId) || !pushes.take(`${userId}>${o.userId}`)) continue;
    await pushToUser(o.userId, (l) => pushText.addedTo(firstOf(m.user.displayName, l), nameOf(m.outing.place), l), {
      // An app from before this opens the shared visit from "outing"; `event` sends a newer one to your own.
      thread: "outings", kind: "outing", collapseId: `added-${outingId}-${userId}`, data: { outingId, event: "added" }, from: userId,
    });
  }
}

/** The same news for Activity, newest first: on visits you'd rated before they did, and are still on. */
export async function addedToYours(userId: string, take: number, before?: Date) {
  const muted = await mutedIds(userId);
  const rows = await prisma.outingMember.findMany({
    where: { toldAt: { not: null, ...(before ? { lt: before } : {}) }, status: "joined", userId: { notIn: [userId, ...muted] }, outing: { members: { some: { userId, status: "joined" } } } },
    include: { user: { select: { id: true, displayName: true, avatarAt: true, username: true } }, outing: { select: { place: true, members: { where: { userId }, select: { toldAt: true, createdAt: true } } } } },
    orderBy: { toldAt: "desc" }, take,
  });
  return rows.flatMap((r) => {
    const mine = r.outing.members[0];
    return mine && (mine.toldAt ?? mine.createdAt) <= r.toldAt! ? [{ outingId: r.outingId, by: r.user, placeName: nameOf(r.outing.place) || undefined, createdAt: r.toldAt! }] : [];
  });
}
