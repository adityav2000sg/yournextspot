import { prisma } from "../prisma.js";
import { blockedIds } from "./social.js";
import { pushToUser } from "./push.js";
import { slidingWindow } from "./rateLimit.js";
import { pushText } from "./pushText.js";

/**
 * "Sam just joined Chili": when someone looks up their contacts (POST /friends/match), the hashes that matched nobody
 * are kept as ContactWatch rows. When a person with one of those hashes later joins (or confirms their phone), each
 * owner gets one push with a way to add them. Only sha256 hashes are kept, never names, numbers or emails; rows go
 * once used, after 180 days, or with the owner's account.
 */
const MAX_PER_OWNER = 3_000;
const KEEP_DAYS = 180;
const perOwner = slidingWindow(3, 24 * 3_600_000, "contactsJoined.perOwner");

export async function watchContacts(ownerId: string, unmatched: string[]): Promise<void> {
  if (unmatched.length === 0) return;
  await prisma.contactWatch.createMany({
    data: unmatched.slice(0, MAX_PER_OWNER).map((hash) => ({ ownerId, hash })),
    skipDuplicates: true,
  });
  const count = await prisma.contactWatch.count({ where: { ownerId } });
  if (count > MAX_PER_OWNER) {
    const old = await prisma.contactWatch.findMany({ where: { ownerId }, orderBy: { createdAt: "asc" }, take: count - MAX_PER_OWNER, select: { hash: true } });
    await prisma.contactWatch.deleteMany({ where: { ownerId, hash: { in: old.map((o) => o.hash) } } });
  }
  await prisma.contactWatch.deleteMany({ where: { createdAt: { lt: new Date(Date.now() - KEEP_DAYS * 86_400_000) } } });
}

/** Tells everyone who had this person in their contacts. Waits until the newcomer has a name. Never throws. */
export async function notifyContactsJoined(userId: string): Promise<number> {
  try {
    const u = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true, emailHash: true, phoneHash: true } });
    const hashes = [u?.emailHash, u?.phoneHash].filter((h): h is string => !!h);
    if (!u?.displayName || hashes.length === 0) return 0;
    const watches = await prisma.contactWatch.findMany({ where: { hash: { in: hashes }, ownerId: { not: userId } }, select: { ownerId: true } });
    const owners = [...new Set(watches.map((w) => w.ownerId))];
    await prisma.contactWatch.deleteMany({ where: { hash: { in: hashes } } });
    if (owners.length === 0) return 0;
    const blocked = await blockedIds(userId);
    const linked = await prisma.friendship.findMany({
      where: { OR: [{ requesterId: userId, addresseeId: { in: owners } }, { addresseeId: userId, requesterId: { in: owners } }] },
      select: { requesterId: true, addresseeId: true },
    });
    const already = new Set(linked.map((l) => (l.requesterId === userId ? l.addresseeId : l.requesterId)));
    let sent = 0;
    for (const ownerId of owners) {
      if (blocked.has(ownerId) || already.has(ownerId) || !perOwner.take(ownerId)) continue;
      await prisma.activityNote.create({ data: { userId: ownerId, kind: "joined", byId: userId } }).catch(() => {});
      void pushToUser(ownerId, (l) => pushText.joined(u.displayName, l), { thread: "friends", kind: "joined", collapseId: `joined-${userId}`, data: { userId, name: (u.displayName ?? "").trim().split(/\s+/)[0] ?? "" } });
      sent++;
    }
    return sent;
  } catch (e) {
    console.warn("Contact joined alert failed:", (e as Error).message);
    return 0;
  }
}
