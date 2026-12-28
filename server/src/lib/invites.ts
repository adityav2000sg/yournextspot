import { prisma } from "../prisma.js";

const WEEK = 7 * 86_400_000;
const FRIENDED_WITHIN_DAYS = 14;

/**
 * The invite ladder's count: people who joined through you. That's anyone whose first link was yours (sourceRef),
 * plus friends who signed up after you and became your friend within 14 days of signing up (they installed from the
 * App Store first, so the link never reached the app, but they found you straight away).
 */
export async function invitedCountOf(userId: string): Promise<number> {
  const rows = await prisma.$queryRaw<{ n: number }[]>`
    SELECT COUNT(DISTINCT id)::int AS n FROM (
      SELECT u.id FROM "User" u WHERE u."sourceRef" = ${userId}
      UNION
      SELECT o.id FROM "Friendship" f
      JOIN "User" o ON o.id = CASE WHEN f."requesterId" = ${userId} THEN f."addresseeId" ELSE f."requesterId" END
      JOIN "User" me ON me.id = ${userId}
      WHERE f.status = 'accepted' AND (f."requesterId" = ${userId} OR f."addresseeId" = ${userId})
        AND o."createdAt" > me."createdAt"
        AND f."createdAt" <= o."createdAt" + make_interval(days => ${FRIENDED_WITHIN_DAYS}::int)
    ) people`;
  return rows[0]?.n ?? 0;
}

/**
 * Someone new used your code or link within a week of signing up: if their first open came from the App Store (or
 * wasn't recorded), the invite gets the credit.
 */
export async function creditInvite(newUserId: string, inviterId: string): Promise<void> {
  if (newUserId === inviterId) return;
  await prisma.user.updateMany({
    where: { id: newUserId, createdAt: { gte: new Date(Date.now() - WEEK) }, OR: [{ source: null }, { source: "appstore" }] },
    data: { source: "invite", sourceRef: inviterId },
  }).catch(() => {});
}
