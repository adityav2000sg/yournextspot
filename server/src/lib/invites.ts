import { prisma } from "../prisma.js";
import { DEMO_FRIEND_CODE } from "./demoFriend.js";

const WEEK = 7 * 86_400_000;
const FRIENDED_WITHIN_DAYS = 14;

export type Invited = { id: string; joinedAt: Date; isFriend: boolean };

/**
 * People who joined through you, newest first. That's anyone whose first link was yours (sourceRef), plus friends who
 * signed up after you and became your friend within 14 days of signing up (they installed from the App Store first, so
 * the link never reached the app, but they found you straight away). Someone who came through another person's link is
 * theirs, not yours, and the demo friend is nobody's.
 */
export async function invitedPeopleOf(userId: string): Promise<Invited[]> {
  return prisma.$queryRaw<Invited[]>`
    WITH mine AS (
      SELECT CASE WHEN f."requesterId" = ${userId} THEN f."addresseeId" ELSE f."requesterId" END AS id, f."createdAt" AS since
      FROM "Friendship" f
      WHERE f.status = 'accepted' AND (f."requesterId" = ${userId} OR f."addresseeId" = ${userId})
    )
    SELECT u.id, u."createdAt" AS "joinedAt", (mine.id IS NOT NULL) AS "isFriend"
    FROM "User" u
    JOIN "User" me ON me.id = ${userId}
    LEFT JOIN mine ON mine.id = u.id
    WHERE u.id <> me.id AND u."friendCode" IS DISTINCT FROM ${DEMO_FRIEND_CODE}
      AND (u."sourceRef" = me.id
        OR (u."sourceRef" IS NULL AND mine.id IS NOT NULL AND u."createdAt" > me."createdAt"
          AND mine.since <= u."createdAt" + make_interval(days => ${FRIENDED_WITHIN_DAYS}::int)))
    ORDER BY u."createdAt" DESC, u.id`;
}

/** The invite ladder's count. */
export async function invitedCountOf(userId: string): Promise<number> {
  return (await invitedPeopleOf(userId)).length;
}

/**
 * Someone new used your code or link within a week of signing up: if their first open came from the App Store (or
 * wasn't recorded), the invite gets the credit. Says whether they're new and yours, however that was recorded.
 */
export async function creditInvite(newUserId: string, inviterId: string): Promise<boolean> {
  if (newUserId === inviterId) return false;
  const fresh = { id: newUserId, createdAt: { gte: new Date(Date.now() - WEEK) } };
  try {
    await prisma.user.updateMany({
      where: { ...fresh, OR: [{ source: null }, { source: "appstore" }] },
      data: { source: "invite", sourceRef: inviterId },
    });
    return (await prisma.user.count({ where: { ...fresh, sourceRef: inviterId } })) > 0;
  } catch (e) {
    console.error("creditInvite failed", e);
    return false;
  }
}
