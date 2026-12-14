import { prisma } from "../prisma.js";

/** Everyone this person has blocked or been blocked by. Neither side sees the other anywhere. */
export async function blockedIds(userId: string) {
  const rows = await prisma.blockedUser.findMany({
    where: { OR: [{ blockerId: userId }, { blockedId: userId }] },
  });
  return new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)));
}
