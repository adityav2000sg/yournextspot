import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";

/** Everyone this person has blocked or been blocked by. Neither side sees the other anywhere. */
export async function blockedIds(userId: string) {
  const rows = await prisma.blockedUser.findMany({
    where: { OR: [{ blockerId: userId }, { blockedId: userId }] },
  });
  return new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)));
}

/**
 * Idempotent: a double tap (two requests at once) ends with one accepted friendship, not a unique-constraint error.
 * True when this made them friends (they weren't already), so the other side is told once.
 */
export async function befriend(a: string, b: string): Promise<boolean> {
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
