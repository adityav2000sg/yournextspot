import { test, after } from "node:test";
import assert from "node:assert/strict";
import { prisma } from "../server/src/prisma.ts";
import { inviteOfferOf } from "../server/src/lib/inviteOffer.ts";
import { PRO_PRODUCTS } from "../server/src/lib/appStore.ts";
import { saveProTransaction } from "../server/src/lib/pro.ts";

// Needs a database with no real codes in it, as in CI.
const tag = `offer-${Date.now()}`, day = 86_400_000;
let n = 0;
const person = (over = {}) => prisma.user.create({ data: { displayName: tag, email: `${tag}-${n++}@example.com`, ...over } });
const wipe = () => prisma.inviteOfferCode.deleteMany({ where: { code: { startsWith: tag } } });
after(async () => { await wipe(); await prisma.user.deleteMany({ where: { displayName: tag } }); await prisma.$disconnect(); });
const load = (code: string, over = {}) => prisma.inviteOfferCode.create({ data: { code: `${tag}-${code}`, createdAt: new Date(Date.now() - day), expiresAt: new Date(Date.now() + 90 * day), ...over } });
const bring = async (id: string, many: number, createdAt = new Date()) => { for (let i = 0; i < many; i++) await person({ sourceRef: id, createdAt }); };

test("25% off for three new friends: one code each, for friends who joined since it began, and never taken back once shown", async () => {
  const [a, b, c, payer] = [await person(), await person(), await person(), await person()];
  await bring(a.id, 2);
  assert.deepEqual(await inviteOfferOf(a.id), { live: false });   // no codes loaded: no offer
  await load("1"); await load("2"); await load("old", { expiresAt: new Date(Date.now() - 1000) });

  // Two came, and one from before it began doesn't count.
  await bring(a.id, 1, new Date(Date.now() - 5 * day));
  assert.deepEqual(await inviteOfferOf(a.id), { live: true, need: 3, joined: 2, left: 100, redeemUrl: null });
  await bring(a.id, 1);
  const [one, two] = await Promise.all([inviteOfferOf(a.id), inviteOfferOf(a.id)]);   // two phones at once
  assert.ok(one.live && two.live && one.redeemUrl && one.redeemUrl === two.redeemUrl, JSON.stringify([one, two]));
  assert.match(one.redeemUrl, /^https:\/\/apps\.apple\.com\/redeem\?ctx=offercodes&id=6843389615&code=offer-/);
  assert.equal(await prisma.inviteOfferCode.count({ where: { code: { startsWith: tag }, takenAt: { not: null } } }), 1);

  // In their free week it still counts; once they pay, it's gone.
  const sub = { productId: PRO_PRODUCTS[0], revokedAt: null, expiresAt: new Date(Date.now() + 7 * day), currency: "USD", sandbox: false };
  await saveProTransaction({ ...sub, originalId: `${tag}-p`, signedAt: new Date(), trial: true, priceMilli: 0 }, payer.id);
  assert.equal((await inviteOfferOf(payer.id)).live, true);
  await saveProTransaction({ ...sub, originalId: `${tag}-p`, signedAt: new Date(Date.now() + 1000), trial: false, priceMilli: 49_990 }, payer.id);
  assert.deepEqual(await inviteOfferOf(payer.id), { live: false });

  // The last code goes to one of two at once. The other is owed one: it stays live, and comes with the next load.
  await bring(b.id, 3); await bring(c.id, 3);
  const last = await Promise.all([inviteOfferOf(b.id), inviteOfferOf(c.id)]);
  assert.equal(last.filter((o) => o.live && o.redeemUrl).length, 1, JSON.stringify(last));
  assert.ok(last.every((o) => o.live && o.joined === 3));
  const owed = last[0].live && last[0].redeemUrl ? c : b;
  await load("3");
  const paid = await inviteOfferOf(owed.id);
  assert.ok(paid.live && paid.redeemUrl?.endsWith("-3"));

  // Enough have earned it: nobody new is shown it, whoever was still can earn it, and a deleted account's code isn't reused.
  await load("4");
  const [seen, late] = [await person(), await person()];
  assert.equal((await inviteOfferOf(seen.id, 4)).live, true);
  await prisma.user.delete({ where: { id: a.id } });
  assert.deepEqual(await inviteOfferOf(late.id, 3), { live: false });
  await bring(seen.id, 3);
  const still = await inviteOfferOf(seen.id, 3);
  assert.ok(still.live && still.left === 1 && still.redeemUrl?.endsWith("-4"), JSON.stringify(still));
});
