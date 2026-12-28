import assert from "node:assert/strict";
import test from "node:test";

// A café logged by one friend must stay a café on their side whatever the other friend's copy says.
// Skipped without a database; CI has one.
test("a shared visit never changes the kind of place on someone else's visit", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { correctKind, joinOuting, spreadShared } = await import("../server/src/routes/outings.ts");
  const tag = `kind-${Date.now()}`;
  const user = (n: string) => prisma.user.create({ data: { email: `${tag}-${n}@example.com` } });
  const a = await user("a"), b = await user("b");
  const at = new Date("2026-12-28T09:00:00Z");
  const place = { key: "I1", name: "Orto", experience: "restaurant", cuisine: null, area: null, city: "Dubai", country: "AE", lat: 25.2, lng: 55.25, applePlaceId: "I1" };
  const visit = (userId: string, kind: "coffee" | "restaurant", outingId?: string) => prisma.visitEntry.create({
    data: { userId, clientKey: `${tag}-${userId}`, visitDate: at, verdict: 5, customName: "Orto", customCategory: kind, city: "Dubai", country: "AE",
            lat: 25.2, lng: 55.25, applePlaceId: "I1", ...(outingId ? { outingId } : {}) },
  });
  const outing = await prisma.outing.create({
    data: { creatorId: a.id, place, visitDate: at, members: { create: [{ userId: a.id, status: "joined", visitClientKey: `${tag}-${a.id}` }, { userId: b.id, invitedById: a.id }] } },
  });
  try {
    const cafe = await visit(a.id, "coffee", outing.id);
    // The first person's café reaches a friend who hasn't answered yet.
    await correctKind(cafe, outing);
    const now = await prisma.outing.findUniqueOrThrow({ where: { id: outing.id } });
    assert.equal((now.place as { experience: string }).experience, "coffee");

    // The friend files it as a restaurant and joins: each keeps their own.
    const theirs = await visit(b.id, "restaurant");
    assert.equal(await joinOuting(b.id, outing.id, theirs), outing.id);
    const kind = async (id: string) => (await prisma.visitEntry.findUniqueOrThrow({ where: { id } })).customCategory;
    assert.equal(await kind(theirs.id), "restaurant");
    assert.equal(await kind(cafe.id), "coffee");

    // Then they move the day: the day follows, the café doesn't change, and their rating is still theirs.
    const later = new Date("2026-12-29T09:00:00Z");
    const edited = await prisma.visitEntry.update({ where: { id: theirs.id }, data: { visitDate: later, verdict: 2 } });
    await spreadShared(b.id, edited, ["date"]);
    const mine = await prisma.visitEntry.findUniqueOrThrow({ where: { id: cafe.id } });
    assert.equal(mine.visitDate.getTime(), later.getTime());
    assert.equal(mine.customCategory, "coffee");
    assert.equal(mine.verdict, 5);
  } finally {
    await prisma.outing.deleteMany({ where: { id: outing.id } });
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    await prisma.$disconnect();
  }
});
