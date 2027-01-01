import assert from "node:assert/strict";
import test from "node:test";

// Who sees whose photos on a shared visit: the same people who see them on that person's own page, never the whole
// table. Names, the bill and ratings stay at the table. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
// Made-up keys: links to files are signed here, nothing is fetched.
Object.assign(process.env, { R2_ACCOUNT_ID: "test", R2_ACCESS_KEY_ID: "test", R2_SECRET_ACCESS_KEY: "test" });

type Json = Record<string, any>;

test("a private guest, a friend and a stranger at one table", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { outingsRouter } = await import("../server/src/routes/outings.ts");
  const { sharesTable } = await import("../server/src/lib/follows.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use("/native", outingsRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const tag = `table-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const day = new Date("2026-12-28T09:00:00.000Z");
  const place = { key: "I1", name: "Orto", lat: 25.2, lng: 55.25 };
  const join = async (name: string, over: Json = {}) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, account: "private", publicProfile: true, sharePhotos: true, ...over } });
    return { ...u, token: signToken({ userId: u.id, email: u.email! }) };
  };
  try {
    // Vera is private. Nils is Vera's friend, Lena follows Vera, and Oscar was only at the same table.
    const vera = await join("Vera"), nils = await join("Nils"), lena = await join("Lena"), oscar = await join("Oscar");
    const all = [vera, nils, lena, oscar];
    await prisma.friendship.create({ data: { requesterId: nils.id, addresseeId: vera.id, status: "accepted" } });
    await prisma.follow.create({ data: { followerId: lena.id, followeeId: vera.id, status: "accepted" } });
    await prisma.follow.create({ data: { followerId: oscar.id, followeeId: vera.id, status: "pending" } });
    const outing = await prisma.outing.create({ data: {
      creatorId: nils.id, place, visitDate: day, bill: { currency: "AED", total: 80, mode: "even", parts: all.map((u) => ({ userId: u.id })) },
      members: { create: all.map((u) => ({ userId: u.id, status: "joined", visitClientKey: `${tag}-${u.id}` })) },
    } });
    for (const u of all) {
      await prisma.visitEntry.create({ data: { userId: u.id, clientKey: `${tag}-${u.id}`, outingId: outing.id, customName: "Orto", customCategory: "coffee", lat: 25.2, lng: 55.25, applePlaceId: "I1", verdict: 4, visitDate: day } });
      await prisma.cloudPhoto.create({ data: { userId: u.id, visitClientKey: `${tag}-${u.id}`, objectKey: `${tag}/${u.id}.jpg`, contentType: "image/jpeg", bytes: 10, uploaded: true } });
    }
    const sees = async (who: { token: string }) => {
      const res = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/native/outings/${outing.id}`, { headers: { authorization: `Bearer ${who.token}` } });
      assert.equal(res.status, 200);
      const body = (await res.json()) as Json, o = (body.outing ?? body) as Json;
      return { o, of: (u: { id: string }) => (o.media as Json[]).filter((m) => m.userId === u.id) };
    };

    const friend = await sees(nils), follower = await sees(lena), stranger = await sees(oscar), self = await sees(vera);
    assert.equal(friend.of(vera).length, 1, "a friend sees the photo");
    assert.match(friend.of(vera)[0].url, /^https:/);
    assert.equal(follower.of(vera).length, 1, "so does somebody Vera said yes to");
    assert.match(follower.of(vera)[0].url, /^\/api\/native\/people\//, "without where and when it was taken");
    assert.equal(stranger.of(vera).length, 0, "nobody else at the table does, though they've asked to follow");
    assert.equal(self.of(vera)[0].mine, true);
    assert.equal(self.of(nils).length, 1, "friends both ways");
    assert.equal(self.of(lena).length, 0, "being followed isn't following");
    for (const at of [friend, follower, stranger]) {
      const v = (at.o.people as Json[]).find((p) => p.id === vera.id)!;
      assert.equal(v.name, "Vera");
      assert.equal(v.verdict, 4, "the rating stays at the table");
      assert.equal(at.o.bill.total, 80, "and so does the bill");
      assert.equal(at.o.media.filter((m: Json) => m.mine).length, 1, "your own photos always");
    }

    await prisma.follow.update({ where: { followerId_followeeId: { followerId: oscar.id, followeeId: vera.id } }, data: { status: "accepted" } });
    assert.equal((await sees(oscar)).of(vera).length, 1, "once Vera says yes");

    for (const off of [{ sharePhotos: false }, { shareVisits: false }]) {
      await prisma.user.update({ where: { id: vera.id }, data: { sharePhotos: true, shareVisits: true, ...off } });
      assert.equal((await sees(nils)).of(vera).length, 0, `${JSON.stringify(off)}: not even friends`);
      assert.equal((await sees(lena)).of(vera).length, 0);
      const own = await sees(vera);
      assert.equal(own.of(vera).length, 1, "Vera still sees Vera's");
      assert.equal(own.of(nils).length, 1);
    }

    // Saved by an app that says the whole table sees it: a stranger there does, cleaned, and the dishes, vibes and note.
    const answers = { dishes: JSON.stringify([{ name: "Burrata", qty: 1 }]) }, veras = { userId_clientKey: { userId: vera.id, clientKey: `${tag}-${vera.id}` } };
    await prisma.visitEntry.update({ where: veras, data: { openTable: true, answers, note: "Ask for the window", vibes: ["Cosy"] } });
    await prisma.follow.deleteMany({ where: { followerId: oscar.id } });
    const row = (at: Json) => (at.o.people as Json[]).find((p) => p.id === vera.id)!;
    const now = await sees(oscar);
    assert.equal(now.of(vera).length, 1, "visits switched off on Vera's page, and the table still sees this one");
    assert.match(now.of(vera)[0].url, /^\/api\/native\/people\//, "without where and when it was taken");
    assert.deepEqual([row(now).dishes[0].name, row(now).note, row(now).vibes], ["Burrata", "Ask for the window", ["Cosy"]]);
    assert.equal((now.o.people as Json[]).find((p) => p.id === nils.id)!.note, undefined, "Nils saved his on an older app");
    assert.equal(await sharesTable(oscar.id, vera.id, (await prisma.visitEntry.findUniqueOrThrow({ where: veras })).id), true);

    // Asked and not answered: photos, dishes and the bill, and nothing of what anyone thought.
    const zoe = await join("Zoe");
    await prisma.outingMember.create({ data: { outingId: outing.id, userId: zoe.id, status: "invited", invitedById: vera.id } });
    const asked = await sees(zoe);
    assert.deepEqual([asked.of(vera).length, asked.of(nils).length, row(asked).dishes.length, asked.o.bill.total], [1, 0, 1, 80]);
    assert.deepEqual([row(asked).verdict, row(asked).note, row(asked).vibes], [undefined, undefined, undefined], "say yours first");
    assert.ok(row(asked).visitId, "and it can be reported");
    await prisma.outingMember.updateMany({ where: { outingId: outing.id, userId: zoe.id }, data: { status: "declined" } });
    const veraVisit = (await prisma.visitEntry.findUniqueOrThrow({ where: veras })).id;
    assert.equal(await sharesTable(zoe.id, vera.id, veraVisit), false, "said no: nothing any more");
    await prisma.blockedUser.create({ data: { blockerId: vera.id, blockedId: oscar.id } });
    assert.equal((await sees(oscar)).of(vera).length, 0, "blocked");
    await prisma.blockedUser.deleteMany({ where: { blockerId: vera.id } });
    await prisma.visitEntry.update({ where: veras, data: { openTable: false } });
    await prisma.user.update({ where: { id: vera.id }, data: { sharePhotos: true, shareVisits: true } });

    // From before there were public and private accounts, and never chosen: "The friends you were with can see these photos."
    await prisma.user.update({ where: { id: vera.id }, data: { account: null, publicProfile: false, sharePhotos: false, shareVisits: true } });
    assert.equal((await sees(nils)).of(vera).length, 1, "friends as before");
    await prisma.friendship.deleteMany({ where: { requesterId: nils.id, addresseeId: vera.id } });
    assert.equal((await sees(nils)).of(vera).length, 0, "nobody else");
    await prisma.friendship.create({ data: { requesterId: nils.id, addresseeId: vera.id, status: "accepted" } });
    await prisma.user.update({ where: { id: vera.id }, data: { shareVisits: false } });
    assert.equal((await sees(nils)).of(vera).length, 0, "visits switched off");

    // A public account shows its photos to anyone on Chili, so the table sees them too.
    await prisma.user.update({ where: { id: lena.id }, data: { account: "public" } });
    assert.equal((await sees(oscar)).of(lena).length, 1);
  } finally {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    const ids = (await prisma.user.findMany({ where: { email: { startsWith: tag } }, select: { id: true } })).map((u) => u.id);
    await prisma.outing.deleteMany({ where: { creatorId: { in: ids } } });
    await prisma.user.deleteMany({ where: { id: { in: ids } } });
    await prisma.$disconnect();
  }
});
