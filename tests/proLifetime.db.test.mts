import { test, after } from "node:test";
import assert from "node:assert/strict";
import { prisma } from "../server/src/prisma.ts";
import { FOR_GOOD, isPro, PRO_LIFETIME } from "../server/src/lib/appStore.ts";
import { proNumbers, saveProTransaction } from "../server/src/lib/pro.ts";

const tag = `life-${Date.now()}`;
after(async () => { await prisma.user.deleteMany({ where: { displayName: tag } }); await prisma.$disconnect(); });

test("lifetime outlasts a subscription, isn't monthly income, and goes when it's refunded", async () => {
  const u = await prisma.user.create({ data: { displayName: tag, email: `${tag}@example.com` } });
  const until = async () => (await prisma.user.findUniqueOrThrow({ where: { id: u.id }, select: { proUntil: true } })).proUntil;
  const was = await proNumbers(), soon = new Date(Date.now() + 86_400_000);
  const base = { revokedAt: null, signedAt: new Date(), trial: false, currency: "USD", sandbox: false };
  await saveProTransaction({ ...base, originalId: `${tag}-m`, productId: "com.adityavaidya.chili.pro.monthly", expiresAt: soon, priceMilli: 5_990 }, u.id);
  await saveProTransaction({ ...base, originalId: `${tag}-l`, productId: PRO_LIFETIME, expiresAt: FOR_GOOD, priceMilli: 149_990 }, u.id);
  assert.deepEqual(await until(), FOR_GOOD);
  const now = await proNumbers();
  assert.equal(now.lifetime - was.lifetime, 1);
  assert.equal(now.paying - was.paying, 1);
  assert.equal(Math.round(((now.monthly.USD ?? 0) - (was.monthly.USD ?? 0)) * 100), 599);
  // Refunded: back to the month that's still running. Apple's note carries no account.
  await saveProTransaction({ ...base, originalId: `${tag}-l`, productId: PRO_LIFETIME, expiresAt: FOR_GOOD, priceMilli: 149_990, signedAt: new Date(Date.now() + 1000), revokedAt: new Date() }, null);
  assert.deepEqual(await until(), soon);
  assert.equal(isPro({ proUntil: await until() }), true);
});
