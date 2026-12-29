import assert from "node:assert/strict";
import test from "node:test";
import { proAskEvery } from "../server/src/env.ts";

test("how often to ask as Chili opens: a whole number, or every time", () => {
  assert.deepEqual([undefined, "", "1", " 3 ", "0", "-1", "2.5", "often"].map(proAskEvery), [1, 1, 1, 3, 0, 1, 1, 1]);
});

// Against a real Postgres. Skipped without a database; CI has one.
test("who comes back the week after, by how often they open Chili", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { comeBack, sgDay, addDays } = await import("../server/src/lib/growth.ts");
  const { countPro } = await import("../server/src/lib/proSeen.ts");
  const tag = `back-${Date.now()}`, today = sgDay();
  const monday = addDays(today, 1 - (new Date(`${today}T12:00:00Z`).getUTCDay() || 7)), wk = addDays(monday, -14);
  const row = async () => (await comeBack()).find((w) => w.week === wk) ?? { week: wk, asks: 0, few: { people: 0, back: 0 }, often: { people: 0, back: 0 } };
  const person = async (days: number[], over = {}) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${Math.random()}@example.com`, displayName: tag, ...over } });
    await prisma.activeDay.createMany({ data: days.map((d) => ({ userId: u.id, day: addDays(wk, d) })) });
  };
  const was = await row();
  try {
    await person([0, 2, 6, 13]);                 // often, and back on the last day of the week after
    await person([0, 1, 2]);                     // often, then gone
    await person([3, 7]); await person([6, 14]); // now and then: back, and back too late to count
    await person([0, 1, 2, 8], { proUntil: new Date(Date.now() + 86_400_000) });   // has Pro, so never asked
    await countPro("open", "seen", true, addDays(wk, 6)); await countPro("open", "seen", false, addDays(wk, 7));
    const now = await row();
    const less = (a: { people: number; back: number }, b: { people: number; back: number }) => [a.people - b.people, a.back - b.back];
    assert.deepEqual([less(now.often, was.often), less(now.few, was.few), now.asks - was.asks], [[2, 1], [2, 1], 1]);
    assert.ok((await comeBack()).every((w) => w.week <= wk), "only weeks whose week after is over");
  } finally {
    await prisma.user.deleteMany({ where: { displayName: tag } });
    await prisma.setupStepDay.deleteMany({ where: { flow: "pro-open", day: { in: [addDays(wk, 6), addDays(wk, 7)] } } });
    await prisma.$disconnect();
  }
});
