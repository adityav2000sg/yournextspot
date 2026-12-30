import assert from "node:assert/strict";
import test from "node:test";
import { pushText, quoted } from "../server/src/lib/pushText.ts";

test("the app's own words, whoever says them", () => {
  const v = { who: "Sara", place: "Kiln", verdict: 5, kind: "restaurant", area: null, note: null, yesterday: false };
  assert.deepEqual(pushText.wentTo(v, "en"), { title: "Sara went to Kiln", body: "It's on your hit list, and the verdict was Obsessed." });
  assert.deepEqual(pushText.wentTo({ ...v, yesterday: true, note: "Clay pot glass noodles. Counter seats only." }, "en"),
    { title: "Sara went to Kiln yesterday", body: "It's on your hit list, and the verdict was Obsessed. “Clay pot glass noodles. Counter seats only”." });
  assert.equal(pushText.lovedIt(v, "en").body, "You haven't been yet.");
  assert.equal(pushText.lovedIt({ ...v, kind: "coffee", area: "Soho", note: "Best flat white in town!" }, "en").body, "A café in Soho. “Best flat white in town!”");
  assert.equal(pushText.lovedIt({ ...v, kind: "bar", area: "Praga" }, "pl").body, "Bar, Praga.");
  assert.deepEqual([pushText.lovedIt(v, "en").title, pushText.lovedIt({ ...v, verdict: 4 }, "en").title], ["Sara is obsessed with Kiln", "Sara would go back to Kiln"]);
  for (const l of ["es", "pt-BR", "pt-PT", "pl"] as const) for (const f of [pushText.wentTo, pushText.lovedIt]) assert.ok(f(v, l).title.includes("Kiln") && f(v, l).title.includes("Sara"));
});

test("a friend's note is said whole, or its first sentence, or not at all", () => {
  assert.equal(quoted(null), null);
  assert.equal(quoted("ok"), null);
  assert.equal(quoted("  Sit at\n the counter. "), "“Sit at the counter”.");
  assert.equal(quoted("Get the crab. " + "And then everything else on the menu, twice over. ".repeat(4)), "“Get the crab”.");
  assert.equal(quoted("so good ".repeat(30)), null);
});

// Who hears what, and when, against a real Postgres. Skipped without a database; CI has one.
test("a friend's visit, told once, soon, to whoever it matters to", { skip: !process.env.DATABASE_URL }, async (t) => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { tellFriendNews, HIT_LIST } = await import("../server/src/lib/friendNews.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  const tag = `news-${Date.now()}`, MIN = 60_000, HOUR = 60 * MIN;
  // Noon in Dubai today, and everything is counted from there.
  const noon = new Date(`${new Date().toISOString().slice(0, 10)}T08:00:00Z`).getTime();
  const told: string[] = [], sentTo: { opts: Record<string, unknown> }[] = [];
  const push = async (to: string, line: unknown, opts: Record<string, unknown>) => {
    told.push(`${names.get(to)}: ${(line as (l: string) => { title: string })("en").title}`); sentTo.push({ opts }); return true;
  };
  const names = new Map<string, string>();
  const run = async (at = noon) => { told.length = 0; await tellFriendNews(at, push as never); return told.filter((x) => !x.startsWith("undefined")).sort(); };
  let n = 0;
  const person = async (name: string, o: { app?: boolean; zone?: string | null; since?: number } = {}) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${name}-${n++}@example.com`, displayName: name, homeCity: tag, timeZone: o.zone === undefined ? "Asia/Dubai" : o.zone } });
    names.set(u.id, name);
    await prisma.pushToken.create({ data: { token: `${tag}-${n++}`, userId: u.id, friendNewsSince: o.app === false ? null : new Date(o.since ?? noon - 48 * HOUR) } });
    return u.id;
  };
  const visit = (userId: string, place: string, agoMin: number, over = {}) => prisma.visitEntry.create({ data: {
    userId, clientKey: `${tag}-${n++}`, customName: place, applePlaceId: `${tag}-${place}`, customCategory: "restaurant", city: tag, lat: 25.2, lng: 55.27, verdict: 5,
    visitDate: new Date(noon - agoMin * MIN), createdAt: new Date(noon - agoMin * MIN), ...over } });
  const wants = (userId: string, place: string) => prisma.placeList.create({ data: { userId, clientKey: HIT_LIST, name: "Hit list",
    items: { create: { placeKey: `${tag}-${place}`, place: { key: `${tag}-${place}`, name: place, experience: "restaurant", city: tag, lat: 25.2, lng: 55.27 } } } } });
  /** A friend who logs, and a reader, with nothing else going on. */
  const pair = async (o = {}) => { const sara = await person("Sara"), ben = await person("Ben", o); await befriend(sara, ben); return { sara, ben }; };
  const fresh = (name: string, f: () => Promise<void>) => t.test(name, async () => {
    try { await f(); } finally { await prisma.outing.deleteMany({ where: { members: { some: { userId: { in: [...names.keys()] } } } } }); await prisma.user.deleteMany({ where: { id: { in: [...names.keys()] } } }); }
  });

  try {
    await fresh("their hit list, once, after a quarter of an hour, with the photo asked for", async () => {
      const { sara, ben } = await pair(); await wants(ben, "Kiln");
      const v = await visit(sara, "Kiln", 10, { verdict: 2 });
      assert.deepEqual(await run(), [], "too soon");
      assert.deepEqual(await run(noon + 6 * MIN), ["Ben: Sara went to Kiln"]);
      const { opts } = sentTo.at(-1)!;
      assert.deepEqual([opts.photoOf, opts.friendNews, opts.from, opts.kind], [v.id, true, sara, "visit"]);
      assert.deepEqual(await run(noon + 12 * MIN), [], "once");
    });
    await fresh("loved in their city, not been", async () => {
      const { sara } = await pair(); await visit(sara, "Orto", 20, { verdict: 4 });
      assert.deepEqual(await run(), ["Ben: Sara would go back to Orto"]);
    });
    await fresh("nothing worth saying", async () => {
      const { sara, ben } = await pair();
      await visit(sara, "Solid", 20, { verdict: 3 });
      await visit(sara, "Far", 21, { city: "Elsewhere", lat: 48, lng: 2 });
      await visit(sara, "Known", 22); await visit(ben, "Known", 9000);
      await visit(sara, "Old", 23, { visitDate: new Date(noon - 90 * 24 * HOUR) });
      assert.deepEqual(await run(), []);
    });
    await fresh("several in a go are one, the hit list first", async () => {
      const { sara, ben } = await pair(); await wants(ben, "Kiln");
      await visit(sara, "Kiln", 30, { verdict: 3 }); await visit(sara, "Orto", 25); await visit(sara, "Bar", 5);
      assert.deepEqual(await run(), [], "still logging");
      assert.deepEqual(await run(noon + 11 * MIN), ["Ben: Sara went to Kiln"]);
      assert.deepEqual(await run(noon + 20.5 * HOUR), [], "the others went with it");
    });
    await fresh("one a day across friends", async () => {
      const { sara, ben } = await pair(); const omar = await person("Omar"); await befriend(omar, ben);
      await visit(sara, "Orto", 20); await visit(omar, "Bar", 30, { verdict: 4 });
      const got = await run();
      assert.deepEqual(got.filter((x) => x.startsWith("Ben")), ["Ben: Sara is obsessed with Orto"]);
      assert.deepEqual((await run(noon + HOUR)).filter((x) => x.startsWith("Ben")), []);
    });
    await fresh("night waits for the morning", async () => {
      const { sara } = await pair(); await visit(sara, "Orto", -11 * 60);   // 11pm
      assert.deepEqual(await run(noon + 12 * HOUR), []);
      assert.deepEqual(await run(noon + 20.5 * HOUR), ["Ben: Sara is obsessed with Orto"]);
    });
    await fresh("not an app that says it itself, a zone nobody knows, or a visit from before the update", async () => {
      const { sara } = await pair({ app: false });
      for (const o of [{ zone: null }, { since: noon - 5 * MIN }]) await befriend(sara, await person("Ben", o));
      await visit(sara, "Orto", 20);
      assert.deepEqual(await run(), []);
    });

    await fresh("a phone says it's stopped, and can take it back", async () => {
      process.env.JWT_SECRET ??= "test-secret-test-secret-test-secret";
      const express = (await import("../node_modules/express/index.js")).default;
      const { signToken } = await import("../server/src/lib/auth.ts");
      const { nativeRouter } = await import("../server/src/routes/native.ts");
      const app = express(); app.use(express.json()); app.use(nativeRouter);
      const server = app.listen(0), { port } = server.address() as { port: number };
      const token = `${Date.now()}`.padStart(64, "a");
      const put = async (userId: string, body: object) => {
        const r = await fetch(`http://127.0.0.1:${port}/me/push`, { method: "PUT", headers: { authorization: `Bearer ${signToken({ userId, email: `${tag}@example.com` })}`, "content-type": "application/json" }, body: JSON.stringify({ token, ...body }) });
        assert.equal(r.status, 200);
        return (await prisma.pushToken.findUniqueOrThrow({ where: { token } })).friendNewsSince?.getTime() ?? null;
      };
      try {
        const { sara, ben } = await pair();
        assert.equal(await put(ben, {}), null, "an older app");
        const first = await put(ben, { friendNews: true });
        assert.ok(first);
        assert.equal(await put(ben, { friendNews: true }), first, "opening Chili again changes nothing");
        assert.ok((await put(sara, { friendNews: true }))! > first, "someone else on this phone starts afresh");
        assert.equal(await put(sara, {}), null, "back to an older app");
      } finally { server.close(); server.closeAllConnections(); }
    });

    const stopped: [string, (sara: string, ben: string, visitId: string) => Promise<unknown>][] = [
      ["Friends switched off", (_s, ben) => prisma.pushToken.updateMany({ where: { userId: ben }, data: { friends: false } })],
      ["muted", (sara, ben) => prisma.friendMute.create({ data: { userId: ben, mutedId: sara } })],
      ["blocked by the reader", (sara, ben) => prisma.blockedUser.create({ data: { blockerId: ben, blockedId: sara } })],
      ["blocked by the friend", (sara, ben) => prisma.blockedUser.create({ data: { blockerId: sara, blockedId: ben } })],
      ["not sharing visits", (sara) => prisma.user.update({ where: { id: sara }, data: { shareVisits: false } })],
      ["banned", (sara) => prisma.user.update({ where: { id: sara }, data: { bannedAt: new Date() } })],
      ["Just me", (_s, _b, id) => prisma.visitEntry.update({ where: { id }, data: { justMe: true } })],
      ["reported", (_s, ben, id) => prisma.contentReport.create({ data: { reporterId: ben, visitId: id, reason: "other" } })],
      ["only a request", (sara, ben) => prisma.friendship.updateMany({ where: { OR: [{ requesterId: sara, addresseeId: ben }, { requesterId: ben, addresseeId: sara }] }, data: { status: "pending" } })],
      ["already read in Chili", async (sara, ben, id) => {
        const { spotKey } = await import("../server/src/lib/friendStats.ts");
        await prisma.takeSeen.create({ data: { viewerId: ben, ownerId: sara, spot: spotKey(await prisma.visitEntry.findUniqueOrThrow({ where: { id } })) } });
      }],
      ["tagged on it", async (sara, ben, id) => {
        const o = await prisma.outing.create({ data: { creatorId: sara, place: {}, visitDate: new Date(), members: { create: [{ userId: sara, status: "joined" }, { userId: ben, status: "invited", invitedById: sara }] } } });
        await prisma.visitEntry.update({ where: { id }, data: { outingId: o.id } });
      }],
    ];
    for (const [name, stop] of stopped) await fresh(name, async () => {
      const { sara, ben } = await pair(); const eve = await person("Eve"); await befriend(sara, eve);
      const v = await visit(sara, "Orto", 20);
      await stop(sara, ben, v.id);
      const got = await run();
      assert.ok(!got.some((x) => x.startsWith("Ben")), got.join());
      // Stopped for Ben alone, not because nothing was sent at all.
      if (!["not sharing visits", "banned", "Just me", "reported"].includes(name)) assert.deepEqual(got, ["Eve: Sara is obsessed with Orto"]);
    });
  } finally { await prisma.$disconnect(); }
});
