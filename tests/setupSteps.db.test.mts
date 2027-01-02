import assert from "node:assert/strict";
import test from "node:test";

// Against a real Postgres, like the invite count. Skipped without a database; CI has one.
test("setup steps add up per flow, inside the window", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { SETUP_STEPS, countSetupStep, setupFunnel } = await import("../server/src/lib/setupSteps.ts");
  const today = "2001-03-31";   // long before any real count
  try {
    assert.deepEqual(await setupFunnel(30, today), []);
    await Promise.all([1, 2, 3].map(() => countSetupStep("first-open", "opening", today)));
    await countSetupStep("first-open", "opening", "2001-03-02");
    await countSetupStep("first-open", "opening", "2001-03-01");   // a day too old
    await countSetupStep("first-open", "places", today);
    const [flow, ...rest] = await setupFunnel(30, today);
    assert.equal(rest.length, 0);
    assert.equal(flow.flow, "first-open");
    assert.deepEqual(flow.steps.map((s) => s.count), SETUP_STEPS.map((s) => (s === "opening" ? 4 : s === "places" ? 1 : 0)), "every screen in order, the ones nobody reached at nought");
  } finally {
    await prisma.setupStepDay.deleteMany({ where: { day: { startsWith: "2001-" } } });
    await prisma.$disconnect();
  }
});
