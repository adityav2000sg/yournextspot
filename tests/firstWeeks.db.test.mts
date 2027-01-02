import assert from "node:assert/strict";
import test from "node:test";

// Against a real Postgres. Skipped without a database; CI has one.
test("new people are counted once each for alerts, a friend and a logged place, and only inside the window", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { firstWeeks } = await import("../server/src/lib/growth.ts");
  const tag = `firstweeks-${Date.now()}`;
  // A window nobody else is in: two weeks in 2001.
  const now = new Date("2001-03-15T12:00:00Z"), inside = new Date("2001-03-10T12:00:00Z"), before = new Date("2001-02-01T12:00:00Z");
  const ids: string[] = [];
  const person = async (name: string, createdAt: Date) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, createdAt } });
    ids.push(u.id);
    return u.id;
  };
  try {
    assert.deepEqual(await firstWeeks(14, now), { people: 0, alerts: 0, friend: 0, logged: 0 }, "a clean window to test in");
    const [a, b, c, old] = [await person("a", inside), await person("b", inside), await person("c", inside), await person("old", before)];
    // a: two phones, two friends, two visits. Still one of each.
    await prisma.pushToken.createMany({ data: [{ token: `${tag}-1`, userId: a }, { token: `${tag}-2`, userId: a }, { token: `${tag}-3`, userId: old }] });
    await prisma.friendship.create({ data: { requesterId: a, addresseeId: b, status: "accepted" } });
    await prisma.friendship.create({ data: { requesterId: old, addresseeId: a, status: "accepted" } });
    // c only has a request waiting: not a friend yet.
    await prisma.friendship.create({ data: { requesterId: old, addresseeId: c, status: "pending" } });
    const log = (userId: string, verdict: number | null) => prisma.visitEntry.create({ data: { userId, customName: "Orto", customCategory: "coffee", visitDate: inside, verdict } });
    await log(a, 4); await log(a, 5);
    // Saved to go to, never rated: not a logged place.
    await log(c, null);
    assert.deepEqual(await firstWeeks(14, now), { people: 3, alerts: 1, friend: 2, logged: 1 });
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: ids } } });
  }
});
