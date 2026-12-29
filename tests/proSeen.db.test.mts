import assert from "node:assert/strict";
import test from "node:test";

test("the Pro screen's counts add up, and never mix with the first open", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { countPro, proFunnel } = await import("../server/src/lib/proSeen.ts");
  const { setupFunnel } = await import("../server/src/lib/setupSteps.ts");
  const today = "2002-03-31";
  try {
    assert.equal((await proFunnel(30, today)).trialPercent, null);
    await Promise.all(Array.from({ length: 20 }, () => countPro("trip", "seen", true, today)));
    await countPro("trip", "seen", false, today);
    await countPro("picks", "seen", false, "2002-03-01");   // a day too old
    await countPro("trip", "trial", true, today);
    const f = await proFunnel(30, today);
    assert.deepEqual([f.opened, f.people, f.trials, f.bought, f.trialPercent, f.boughtPercent], [21, 20, 1, 0, 5, 0]);
    assert.deepEqual(f.from, [{ from: "trip", opened: 21, people: 20, trials: 1, bought: 0 }]);
    assert.deepEqual(await setupFunnel(30, today), []);
  } finally {
    await prisma.setupStepDay.deleteMany({ where: { day: { startsWith: "2002-" } } });
    await prisma.$disconnect();
  }
});
