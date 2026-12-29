import assert from "node:assert/strict";
import test from "node:test";

// Against a real Postgres. Skipped without a database; CI has one.
test("day 7 and day 30 count their own week, and the editors and the demo friend don't count", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { env } = await import("../server/src/env.ts");
  const { DEMO_EMAIL } = await import("../server/src/lib/demoFriend.ts");
  const { cohorts, loggers, sgDay, addDays, sgDayEnd } = await import("../server/src/lib/growth.ts");
  const tag = `cohort-${Date.now()}`;
  const editor = `${tag}-Editor@example.com`;
  env.adminEmails.push(editor.toLowerCase());
  // Everyone joins on the Sunday of a week 7 weeks back: old enough for every rate.
  const today = sgDay();
  const weekday = new Date(`${today}T12:00:00Z`).getUTCDay() || 7;
  const monday = addDays(today, 1 - weekday - 49), joined = addDays(monday, 6);
  const noon = (day: string) => new Date(sgDayEnd(day).getTime() - 12 * 3_600_000);
  const users: string[] = [];
  const person = async (email: string, days: number[]) => {
    const u = await prisma.user.create({ data: { email, displayName: "T", createdAt: noon(joined) } });
    users.push(u.id);
    await prisma.activeDay.createMany({ data: days.map((d) => ({ userId: u.id, day: addDays(joined, d) })) });
    return u.id;
  };
  const row = async () => (await cohorts(12)).find((c) => c.week === monday);
  const [before, logBefore] = [await row(), await loggers(noon(joined))];
  const madeDemo = !(await prisma.user.findUnique({ where: { email: DEMO_EMAIL } }));
  try {
    assert.equal(before, undefined, "a clean week to test in");
    const a = await person(`${tag}-a@example.com`, [0, 1, 13]);   // next day, and in the week from day 7
    await person(`${tag}-b@example.com`, [0, 20, 40]);            // neither week: the old count gave them day 7 and day 30
    await person(`${tag}-c@example.com`, [0, 6, 14, 29, 37]);     // the days either side of both weeks
    const d = await person(`${tag}-d@example.com`, [30]);
    const e = await person(editor, [1, 7, 30]);
    if (madeDemo) await person(DEMO_EMAIL, [1, 7, 30]);
    assert.deepEqual(await row(), { week: monday, size: 4, d1: 0.25, d7: 0.25, d30: 0.25 });

    const log = (userId: string, at: Date, verdict: number | null = 4) => prisma.visitEntry.create({ data: { userId, customName: "Orto", customCategory: "coffee", visitDate: at, createdAt: at, verdict } });
    await log(a, noon(addDays(joined, 1))); await log(a, new Date());   // two days, one this week
    await log(d, noon(joined)); await log(d, noon(joined));             // twice on one day
    await log(e, new Date());
    const now = await loggers(noon(joined));   // other tests add people of today meanwhile
    assert.deepEqual({ week: now.week - logBefore.week, ever: now.ever - logBefore.ever, again: now.again - logBefore.again, people: now.people - logBefore.people },
      { week: 1, ever: 2, again: 1, people: 4 });
  } finally {
    env.adminEmails.pop();
    await prisma.user.deleteMany({ where: { id: { in: users } } });
    await prisma.$disconnect();
  }
});
