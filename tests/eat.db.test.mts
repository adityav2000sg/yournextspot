import assert from "node:assert/strict";
import test from "node:test";

test("scans of the hoodie are counted apart from links people send on", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { countEat, eatNumbers } = await import("../server/src/lib/eat.ts");
  try {
    await Promise.all([countEat("h", ["scan", "people"], "2004-05-06"), countEat("h", ["scan"], "2004-05-06"), countEat("s", ["scan", "people"], "2004-05-06")]);
    await countEat("h", ["store"], "2004-05-06");
    await countEat("h", ["scan"], "2004-05-04");
    assert.deepEqual(await eatNumbers(1, "2004-05-06"), { hoodie: { scan: 2, people: 1, store: 1 }, shared: { scan: 1, people: 1 } });
    assert.equal((await eatNumbers(30, "2004-05-06")).hoodie.scan, 3);
  } finally {
    await prisma.setupStepDay.deleteMany({ where: { day: { startsWith: "2004-" } } });
    await prisma.$disconnect();
  }
});
