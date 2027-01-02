import assert from "node:assert/strict";
import test from "node:test";

// Against a real Postgres. Skipped without a database; CI has one.
test("a week between friends: likes, comments, and who was tagged and rated it themselves", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { habitWeek } = await import("../server/src/lib/habit.ts");
  const tag = `habit-${Date.now()}`;
  // A week nobody else is in, in 2001.
  const now = new Date("2001-03-15T12:00:00Z"), inside = new Date("2001-03-12T12:00:00Z"), before = new Date("2001-03-01T12:00:00Z");
  const ids: string[] = [], outings: string[] = [];
  const person = async (name: string) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, createdAt: before } });
    ids.push(u.id);
    return u.id;
  };
  const counts = async () => { const { asked: _, ...rest } = await habitWeek(7, now); return rest; };
  try {
    assert.deepEqual(await counts(), { likes: 0, comments: 0, tagged: 0, rated: 0 }, "a clean week to test in");
    const [a, b, c] = [await person("a"), await person("b"), await person("c")];
    const visit = await prisma.visitEntry.create({ data: { userId: a, customName: "Orto", customCategory: "coffee", visitDate: inside, verdict: 4 } });
    await prisma.visitChili.create({ data: { visitId: visit.id, userId: b, createdAt: inside } });
    await prisma.visitChili.create({ data: { visitId: visit.id, userId: c, createdAt: before } });
    await prisma.visitComment.create({ data: { visitId: visit.id, userId: b, text: "Went too", createdAt: inside } });
    const outing = await prisma.outing.create({ data: { creatorId: a, place: { name: "Orto" }, visitDate: inside } });
    outings.push(outing.id);
    // a logged it and tagged b and c. Only b has added a rating.
    await prisma.outingMember.createMany({ data: [
      { outingId: outing.id, userId: a, createdAt: inside },
      { outingId: outing.id, userId: b, invitedById: a, visitClientKey: "k1", createdAt: inside },
      { outingId: outing.id, userId: c, invitedById: a, createdAt: inside },
    ] });
    assert.deepEqual(await counts(), { likes: 1, comments: 1, tagged: 2, rated: 1 });
  } finally {
    await prisma.outing.deleteMany({ where: { id: { in: outings } } });
    await prisma.user.deleteMany({ where: { id: { in: ids } } });
  }
});
