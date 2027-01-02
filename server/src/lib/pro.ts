import { prisma } from "../prisma.js";
import { giftedPro } from "./foundingCreators.js";
import { PRO_LIFETIME, type ProTransaction } from "./appStore.js";

/** Sets User.proUntil from their subscriptions, the latest end of any that wasn't refunded, or what giftedPro gives (the founder, a First Edition's free year) if that runs longer. */
export async function refreshPro(userId: string) {
  const [best, user] = await Promise.all([
    prisma.proSubscription.findFirst({ where: { userId, revokedAt: null }, orderBy: { expiresAt: "desc" }, select: { expiresAt: true } }),
    prisma.user.findUnique({ where: { id: userId }, select: { founder: true, username: true, friendCode: true, inviteCode: true, editionUntil: true } }),
  ]);
  if (!user) return;
  const paid = best?.expiresAt ?? null;
  await prisma.user.updateMany({ where: { id: userId }, data: { proUntil: giftedPro({ ...user, proUntil: paid }) ?? paid } });
}

/**
 * Keeps one row per subscription. `userId` is who sent it from the app; a notification from Apple has none and only
 * updates a subscription we know. One subscription is Pro for one Chili account: the last to send it.
 */
export async function saveProTransaction(t: ProTransaction, userId: string | null): Promise<void> {
  const old = await prisma.proSubscription.findUnique({ where: { originalId: t.originalId } });
  const owner = userId ?? old?.userId;
  if (!owner) return;
  // Apple can deliver out of order: an older signature never undoes a newer one, though it can still move the account.
  const { originalId, startedAt, boughtAt, ...rest } = t;
  // Kept once known: a renewal knows nothing of the trial it followed, and a later payment isn't the first.
  const fields = {
    ...rest,
    startedAt: startedAt ?? old?.startedAt ?? null,
    trialEndsAt: t.trial ? t.expiresAt : old?.trialEndsAt ?? null,
    paidAt: old?.paidAt ?? (t.trial ? null : boughtAt ?? t.signedAt),
  };
  if (old && old.signedAt > t.signedAt) await prisma.proSubscription.update({ where: { originalId }, data: { userId: owner } });
  else await prisma.proSubscription.upsert({ where: { originalId }, create: { originalId, ...fields, userId: owner }, update: { ...fields, userId: owner } });
  await refreshPro(owner);
  if (old && old.userId !== owner) await refreshPro(old.userId);
}

/** Who's paying now, for the growth page. Sandbox (TestFlight and App Review) purchases aren't money, so they're left out. */
export async function proNumbers() {
  const live = await prisma.proSubscription.findMany({
    where: { sandbox: false, revokedAt: null, expiresAt: { gt: new Date() } },
    select: { productId: true, trial: true, priceMilli: true, currency: true },
  });
  const forGood = live.filter((s) => s.productId === PRO_LIFETIME);
  const paying = live.filter((s) => !s.trial && s.productId !== PRO_LIFETIME);
  // Before Apple's share, per currency; a yearly plan counts as a twelfth. Bought for good isn't monthly
  // income, so it's counted on its own.
  const monthly: Record<string, number> = {};
  for (const s of paying) {
    if (s.priceMilli === null || !s.currency) continue;
    monthly[s.currency] = (monthly[s.currency] ?? 0) + s.priceMilli / 1000 / (s.productId.endsWith(".yearly") ? 12 : 1);
  }
  for (const c of Object.keys(monthly)) monthly[c] = Math.round(monthly[c] * 100) / 100;
  const trials = live.filter((s) => s.trial && s.productId !== PRO_LIFETIME).length;
  return { trials, lifetime: forGood.length, paying: paying.length, yearly: paying.filter((s) => s.productId.endsWith(".yearly")).length, monthly };
}
