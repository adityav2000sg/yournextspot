import { prisma } from "../prisma.js";
import { isPro } from "./appStore.js";
import { invitedPeopleOf } from "./invites.js";

/**
 * Bring three new friends and Chili Pro's first year is 25% off. Each person who earns it gets an App Store code of
 * their own, so it can't be passed around until it runs out. Nothing is offered until codes are loaded.
 *
 * It's for about the first hundred to earn it, and people are never told so. Once a hundred have, nobody new is shown
 * it, but whoever was keeps it, so somewhat more than a hundred can earn it: load spare codes.
 */
export const FRIENDS_NEEDED = 3;
export const PEOPLE = 100;
const APP_ID = "6843389615";

/** `left` is for us and never shown. */
export type InviteOffer = { live: false } | { live: true; need: number; joined: number; left: number; redeemUrl: string | null };

const redeemUrl = (code: string) => `https://apps.apple.com/redeem?ctx=offercodes&id=${APP_ID}&code=${encodeURIComponent(code)}`;

export async function inviteOfferOf(userId: string, people = PEOPLE): Promise<InviteOffer> {
  const now = new Date();
  const [first, user, trial, mine, earned] = await Promise.all([
    prisma.inviteOfferCode.findFirst({ orderBy: { createdAt: "asc" }, select: { createdAt: true } }),
    prisma.user.findUnique({ where: { id: userId }, select: { proUntil: true, inviteOfferSeenAt: true } }),
    prisma.proSubscription.count({ where: { userId, trial: true, revokedAt: null, expiresAt: { gt: now } } }),
    prisma.inviteOfferCode.findUnique({ where: { userId } }),
    prisma.inviteOfferCode.count({ where: { takenAt: { not: null } } }),
  ]);
  // Someone already paying (or given Pro) has nothing to save. In their free week they still do.
  if (!first || !user || (isPro(user) && !trial)) return { live: false };
  if (mine && mine.expiresAt <= now) return { live: false };
  if (!mine && !user.inviteOfferSeenAt && earned >= people) return { live: false };
  if (!user.inviteOfferSeenAt) await prisma.user.updateMany({ where: { id: userId, inviteOfferSeenAt: null }, data: { inviteOfferSeenAt: now } });

  const joined = (await invitedPeopleOf(userId)).filter((p) => p.joinedAt >= first.createdAt).length;
  const code = mine?.code ?? (joined >= FRIENDS_NEEDED ? await take(userId, now) : null);
  // They earned it, so it's owed: they get it at the next look, once more codes are loaded.
  if (!code && joined >= FRIENDS_NEEDED) console.error("Invite offer: out of App Store codes, load more.");
  return { live: true, need: FRIENDS_NEEDED, joined, left: Math.max(1, people - earned), redeemUrl: code && redeemUrl(code) };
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
