import { test, after } from "node:test";
import assert from "node:assert/strict";
import { prisma } from "../server/src/prisma.ts";
import { saveProTransaction } from "../server/src/lib/pro.ts";
import { countLeaving, leavingKind, proLeaving } from "../server/src/lib/proLeaving.ts";
import type { ProTransaction } from "../server/src/lib/appStore.ts";

const tag = `leave-${Date.now()}`, DAY = 86_400_000;
// A stretch of time nothing else in the tests touches.
const now = new Date("2031-06-30T12:00:00Z"), ago = (d: number) => new Date(now.getTime() - d * DAY);
after(async () => { await prisma.user.deleteMany({ where: { displayName: tag } }); await prisma.$disconnect(); });

const yearly = "com.adityavaidya.chili.pro.yearly", monthly = "com.adityavaidya.chili.pro.monthly";
let n = 0;
async function trial(id: string, started: number, productId = yearly, sandbox = false) {
  const u = await prisma.user.create({ data: { displayName: tag, email: `${tag}-${id}@example.com` } });
  const t: ProTransaction = { originalId: `${tag}-${id}`, productId, expiresAt: ago(started - 30), revokedAt: null, signedAt: ago(started), trial: true, priceMilli: 0, currency: "USD", sandbox, startedAt: ago(started), boughtAt: ago(started) };
  await saveProTransaction(t, u.id);
  return t;
}
const pays = (t: ProTransaction) => saveProTransaction({ ...t, trial: false, priceMilli: 49_990, signedAt: t.expiresAt, boughtAt: t.expiresAt, expiresAt: new Date(t.expiresAt.getTime() + 365 * DAY) }, null);
const note = (type: string, subtype: string | undefined, at: Date, id = `${tag}-${n++}`) => ({ notificationType: type, subtype, notificationUUID: id, signedDate: at.getTime() });
const off = (t: ProTransaction, at: number, id?: string) => countLeaving(note("DID_CHANGE_RENEWAL_STATUS", "AUTO_RENEW_DISABLED", ago(at), id), t);
const on = (t: ProTransaction, at: number) => countLeaving(note("DID_CHANGE_RENEWAL_STATUS", "AUTO_RENEW_ENABLED", ago(at)), t);

test("only news about leaving or coming back counts", () => {
  assert.equal(leavingKind("DID_CHANGE_RENEWAL_STATUS", "AUTO_RENEW_DISABLED"), "cancelled");
  assert.equal(leavingKind("DID_CHANGE_RENEWAL_STATUS", undefined), null);
  assert.equal(leavingKind("SUBSCRIBED", "INITIAL_BUY"), null);
  assert.equal(leavingKind("SUBSCRIBED", "RESUBSCRIBE"), "returned");
  assert.equal(leavingKind("DID_RENEW", undefined), null);
});

test("who left, how soon, who changed their mind and who paid", async () => {
  assert.equal((await proLeaving(30, now)).trialPaidPercent, null, "nobody yet isn't nought percent");
  const atOnce = await trial("once", 20); await off(atOnce, 19.9, `${tag}-same`); await off(atOnce, 19.9, `${tag}-same`);
  const week = await trial("week", 20, monthly); await off(week, 16);
  const late = await trial("late", 35); await off(late, 7); await countLeaving(note("EXPIRED", "VOLUNTARY", ago(5)), late);
  const back = await trial("back", 20); await off(back, 15); await on(back, 14);
  const stays = await trial("stays", 40); await pays(stays);
  const paying = await trial("paying", 45); await pays(paying); await off({ ...paying, trial: false }, 3);
  const test = await trial("sandbox", 35, yearly, true); await off(test, 10);
  await countLeaving(note("EXPIRED", "VOLUNTARY", ago(5)), { ...late, originalId: `${tag}-unknown` });

  const r = await proLeaving(30, now);
  assert.equal(r.cancelledInTrial, 3);
  assert.deepEqual(r.trialDay, { first: 1, firstWeek: 1, later: 1 });
  assert.equal(r.cancelledPaying, 1);
  assert.equal(r.changedTheirMind, 1);
  assert.equal(r.ended, 1);
  assert.deepEqual([r.trialsOver, r.trialsPaid, r.trialPaidPercent], [3, 2, 66.7]);
  assert.deepEqual(r.byPlan.map((p) => [p.plan, p.cancelled]), [["yearly", 3], ["monthly", 1]]);

  // The renewal didn't rub out the trial, nor a second payment the first.
  const row = await prisma.proSubscription.findUniqueOrThrow({ where: { originalId: stays.originalId } });
  assert.deepEqual([row.trial, row.startedAt, row.trialEndsAt, row.paidAt], [false, ago(40), ago(10), ago(10)]);
});

test("deleting the account takes its record along", async () => {
  await prisma.user.deleteMany({ where: { displayName: tag } });
  assert.equal(await prisma.proEvent.count({ where: { originalId: { startsWith: tag } } }), 0);
});
