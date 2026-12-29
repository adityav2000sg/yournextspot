import { prisma } from "../prisma.js";
import { isPro } from "./appStore.js";
import { invitedPeopleOf } from "./invites.js";

/**
 * Bring three new friends and Chili Pro's first year is 25% off. Each person who earns it gets an App Store code of
 * their own, so it can't be passed around until it runs out. Nothing is offered until codes are loaded.
 */
export const FRIENDS_NEEDED = 3;
const APP_ID = "6843389615";

export type InviteOffer = { live: false } | { live: true; need: number; joined: number; left: number; redeemUrl: string | null };

const redeemUrl = (code: string) => `https://apps.apple.com/redeem?ctx=offercodes&id=${APP_ID}&code=${encodeURIComponent(code)}`;

export async function inviteOfferOf(userId: string): Promise<InviteOffer> {
  const now = new Date();
  const [first, user, trial, mine] = await Promise.all([
    prisma.inviteOfferCode.findFirst({ orderBy: { createdAt: "asc" }, select: { createdAt: true } }),
    prisma.user.findUnique({ where: { id: userId }, select: { proUntil: true } }),
    prisma.proSubscription.count({ where: { userId, trial: true, revokedAt: null, expiresAt: { gt: now } } }),
    prisma.inviteOfferCode.findUnique({ where: { userId } }),
  ]);
  // Someone already paying (or given Pro) has nothing to save. In their free week they still do.
  if (!first || !user || (isPro(user) && !trial)) return { live: false };

  const joined = (await invitedPeopleOf(userId)).filter((p) => p.joinedAt >= first.createdAt).length;
  const free = { takenAt: null, expiresAt: { gt: now } };
  if (mine) {
    if (mine.expiresAt <= now) return { live: false };
    return { live: true, need: FRIENDS_NEEDED, joined, left: await prisma.inviteOfferCode.count({ where: free }), redeemUrl: redeemUrl(mine.code) };
  }
  const code = joined >= FRIENDS_NEEDED ? await take(userId, now) : null;
  const left = await prisma.inviteOfferCode.count({ where: free });
  if (!code && !left) return { live: false };
  return { live: true, need: FRIENDS_NEEDED, joined, left, redeemUrl: code && redeemUrl(code) };
}

/** One free code, theirs from now on. Two phones asking at once get the same one, and two people never do. */
async function take(userId: string, now: Date): Promise<string | null> {
  try {
    const rows = await prisma.$queryRaw<{ code: string }[]>`
      UPDATE "InviteOfferCode" SET "userId" = ${userId}, "takenAt" = ${now}
      WHERE code = (SELECT code FROM "InviteOfferCode" WHERE "takenAt" IS NULL AND "expiresAt" > ${now} ORDER BY code LIMIT 1 FOR UPDATE SKIP LOCKED)
      RETURNING code`;
    if (rows[0]) return rows[0].code;
  } catch (e) {
    // They already hold one (the other phone was first).
    if (!(await prisma.inviteOfferCode.count({ where: { userId } }))) throw e;
  }
  return (await prisma.inviteOfferCode.findUnique({ where: { userId } }))?.code ?? null;
}
