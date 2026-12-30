import assert from "node:assert/strict";
import test from "node:test";

test("the app's notifications are counted by kind and never mix with the first open", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { countNudge, nudgeNumbers } = await import("../server/src/lib/nudges.ts");
  const { setupFunnel } = await import("../server/src/lib/setupSteps.ts");
  const today = "2003-06-30";
  try {
    assert.deepEqual(await nudgeNumbers(28, today), []);
    await Promise.all(Array.from({ length: 5 }, () => countNudge("howWasIt", "sent", "2003-06-20")));
    await countNudge("howWasIt", "logged", today);
    await countNudge("walkPast", "sent", today);
    await countNudge("walkPast", "off", today);
    await countNudge("walkPast", "sent", "2003-06-01"); // too old
    assert.deepEqual(await nudgeNumbers(28, today), [
      { kind: "howWasIt", sent: 5, opened: 0, logged: 1, off: 0 },
      { kind: "walkPast", sent: 1, opened: 0, logged: 0, off: 1 },
    ]);
    assert.deepEqual(await setupFunnel(30, today), []);
  } finally {
    await prisma.setupStepDay.deleteMany({ where: { day: { startsWith: "2003-06" } } });
    await prisma.$disconnect();
  }
});
