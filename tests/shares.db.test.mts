import assert from "node:assert/strict";
import test from "node:test";

test("shared cards are counted by week, people apart from cards, and never mix with the first open or Pro", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { countShare, shareWeeks, shareLine } = await import("../server/src/lib/shares.ts");
  const { setupFunnel } = await import("../server/src/lib/setupSteps.ts");
  const { proFunnel } = await import("../server/src/lib/proSeen.ts");
  const today = "2003-04-09"; // a Wednesday: the week starts on Monday the 7th
  const id = "shares-test";
  try {
    assert.equal(shareLine(await shareWeeks(8, today), today), "Cards shared this week: none yet.");
    await prisma.user.create({ data: { id, email: `${id}@example.com`, displayName: "Test" } });
    await prisma.activeDay.createMany({ data: [{ userId: id, day: "2003-04-07" }, { userId: id, day: "2003-04-09" }] });
    await Promise.all(Array.from({ length: 10 }, () => countShare("visit", "sent", false, false, "2003-04-08")));
    await countShare("passport", "saved", true, false, today);
    await countShare("visit", "opened", true, true, today);   // opening the alert is not a share, nor a person sharing
    await countShare("visit", "sent", false, true, today);
    await countShare("visit", "sent", true, false, "2003-04-06");   // Sunday: the week before
    await countShare("visit", "sent", true, false, "2003-02-01");   // too old
    const weeks = await shareWeeks(8, today);
    assert.deepEqual(weeks.map((w) => w.week), ["2003-03-31", "2003-04-07"]);
    assert.deepEqual(weeks[1], {
      week: "2003-04-07", people: 1, active: 1, percent: 100, sent: 11, saved: 1, alertOpened: 1, alertSent: 1, what: { visit: 11, passport: 1 },
    });
    assert.deepEqual([weeks[0].people, weeks[0].active, weeks[0].percent], [1, 0, null]);
    assert.equal(shareLine(weeks, today), "Cards shared this week (without us): 1 person, 12 cards, 100% of everyone who opened Chili.");
    assert.equal(shareLine(weeks, "2003-04-15"), "Cards shared this week: none yet.");
    assert.deepEqual(await setupFunnel(30, today), []);
    assert.equal((await proFunnel(30, today)).opened, 0);
  } finally {
    await prisma.setupStepDay.deleteMany({ where: { day: { startsWith: "2003-" } } });
    await prisma.user.deleteMany({ where: { id } });
    await prisma.$disconnect();
  }
});
