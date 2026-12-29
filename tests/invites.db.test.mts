import assert from "node:assert/strict";
import test from "node:test";

// Runs the invite count against a real Postgres: its SQL once failed only there, which took GET /me down with it.
// Skipped without a database; CI has one.
test("invite count: links and quick friends count, late friends don't", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { invitedCountOf, invitedPeopleOf, creditInvite } = await import("../server/src/lib/invites.ts");
  const tag = `invites-${Date.now()}`;
  const day = 86_400_000;
  const t0 = Date.now() - 100 * day;
  const add = (n: string, after: number, sourceRef?: string) =>
    prisma.user.create({ data: { email: `${tag}-${n}@example.com`, createdAt: new Date(t0 + after * day), ...(sourceRef ? { sourceRef } : {}) } });
  const me = await add("me", 0);
  try {
    assert.equal(await invitedCountOf(me.id), 0);
    await add("link", 1, me.id);
    const quick = await add("quick", 2);
    const late = await add("late", 3);
    const friends = (id: string, on: number) =>
      prisma.friendship.create({ data: { requesterId: me.id, addresseeId: id, status: "accepted", createdAt: new Date(t0 + on * day) } });
    await friends(quick.id, 5);
    await friends(late.id, 40);
    assert.equal(await invitedCountOf(me.id), 2);
    // Came through someone else's link, then became your friend: theirs, not yours.
    const theirs = await add("theirs", 4, late.id);
    await friends(theirs.id, 5);
    assert.equal(await invitedCountOf(me.id), 2);
    assert.equal(await invitedCountOf(late.id), 1);
    const people = await invitedPeopleOf(me.id);
    assert.deepEqual(people.map((p) => [p.id === quick.id, p.isFriend]), [[true, true], [false, false]]);
    // Installed from the App Store, then used your invite: yours, once, and nobody can take it over.
    const now = await prisma.user.create({ data: { email: `${tag}-now@example.com`, source: "appstore" } });
    assert.equal(await creditInvite(now.id, me.id), true);
    assert.equal(await creditInvite(now.id, late.id), false);
    assert.equal(await creditInvite(quick.id, me.id), false);   // too long after signing up to be new
    assert.equal(await invitedCountOf(me.id), 3);
  } finally {
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    await prisma.$disconnect();
  }
});
