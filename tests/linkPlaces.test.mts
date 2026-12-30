import assert from "node:assert/strict";
import test from "node:test";

// Which place a shared post is about. The first test needs nothing; the second goes over the real routes and a database.
const skip = !process.env.DATABASE_URL;
test.after(async () => { if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect(); });

test("one post, however it was shared", async () => {
  process.env.DATABASE_URL ||= "postgresql://nobody@localhost:1/none";
  const { postKey } = await import("../server/src/lib/linkPlaces.ts");
  for (const u of ["https://www.instagram.com/reel/DAbc_12-x/?igsh=abc==", "https://instagram.com/reels/DAbc_12-x", "https://www.instagram.com/eats/reel/DAbc_12-x/", "http://m.instagram.com/p/DAbc_12-x/#a"])
    assert.equal(postKey(u), "instagram:DAbc_12-x", u);
  assert.equal(postKey("https://www.tiktok.com/@eats/video/7234567890123456789?is_from=1"), "tiktok:7234567890123456789");
  assert.equal(postKey("https://eater.com/best/burnt-ends/?utm=x"), "eater.com/best/burnt-ends");
  for (const u of ["https://www.instagram.com/eats/", "https://www.instagram.com/stories/eats/123/", "https://eater.com/", "https://maps.app.goo.gl/abc", "https://maps.apple.com/place?x=1",
    "https://www.google.com/maps/place/x", "http://localhost/reel/a", "http://10.0.0.1/a", "ftp://eater.com/a", "nothing"])
    assert.equal(postKey(u), null, u);
});

test("the next person has it filled in", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { linkPlacesRouter } = await import("../server/src/routes/linkPlaces.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express(); app.use(express.json()); app.use("/api/native", linkPlacesRouter);
  const server = app.listen(0); await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/api/native`, tag = `lp${Date.now()}`;
  const reel = `https://www.instagram.com/reel/${tag}/`;
  const users = await Promise.all(["ana", "ben", "cat", "dan"].map((n) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: n } })));
  try {
    const [ana, ben, cat, dan] = users.map((u) => async (path: string, body: object) => {
      const r = await fetch(base + path, { method: "POST", headers: { "content-type": "application/json", authorization: `Bearer ${signToken({ userId: u.id, email: u.email! })}` }, body: JSON.stringify(body) });
      return { status: r.status, body: await r.json() };
    });
    const burnt = { key: "I1234567890ABCDEF", name: "Burnt Ends", lat: 1.3053, lng: 103.8103 }, atlas = { key: "IFEDCBA0987654321", name: "Atlas", lat: 1.3005, lng: 103.859 };
    assert.equal((await ana("/links/place/find", { url: reel })).body.place, null);
    assert.equal((await ana("/links/place", { url: reel, place: atlas })).body.kept, true);
    const got = await ben("/links/place/find", { url: `${reel}?igsh=ben` });
    assert.deepEqual(got.body, { place: atlas }, "and nothing about who said it");
    // Two say otherwise: they win for everybody else, and your own answer stays yours.
    await ben("/links/place", { url: reel, place: burnt }); await cat("/links/place", { url: reel, place: burnt });
    assert.equal((await dan("/links/place/find", { url: reel })).body.place.name, "Burnt Ends");
    assert.equal((await ana("/links/place/find", { url: reel })).body.place.name, "Atlas");
    // Changing your mind replaces your answer. Somebody banned doesn't count, and deleting an account takes its answer.
    await ana("/links/place", { url: reel, place: burnt });
    assert.equal(await prisma.linkPlace.count({ where: { link: `instagram:${tag}` } }), 3);
    await prisma.user.updateMany({ where: { id: { in: [users[1].id, users[2].id] } }, data: { bannedAt: new Date() } });
    await prisma.user.delete({ where: { id: users[0].id } });
    assert.equal((await dan("/links/place/find", { url: reel })).body.place, null);
    // Only a place on Apple Maps, and only a post.
    assert.equal((await dan("/links/place", { url: reel, place: { ...burnt, key: "my own spot" } })).body.kept, false);
    assert.equal((await dan("/links/place", { url: "https://www.instagram.com/eats/", place: burnt })).body.kept, false);
    assert.equal((await dan("/links/place", { url: reel, place: { name: "x" } })).status, 400);
  } finally {
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } }); server.close();
  }
});
