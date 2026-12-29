import assert from "node:assert/strict";
import test from "node:test";
import type { AddressInfo } from "node:net";

// Rating without the app, verdicts kept sealed until you've rated, and "because of you", through the real routes.
// Skipped without a database; CI has one.
const place = { key: "I1", name: "Orto", experience: "coffee", city: "Dubai", country: "AE", lat: 25.2, lng: 55.25, applePlaceId: "I1" };

test("rating in the browser, sealed verdicts and because of you", { skip: !process.env.DATABASE_URL }, async (t) => {
  process.env.JWT_SECRET ??= "test-secret-test-secret-test-secret";
  const express = (await import("../node_modules/express/index.js")).default;
  const { prisma } = await import("../server/src/prisma.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  const { tellLed, TELL_AFTER_MS } = await import("../server/src/lib/ledTo.ts");
  const app = express();
  app.use(express.json());
  for (const [file, name] of [["outings", "outingsRouter"], ["native", "nativeRouter"], ["people", "peopleRouter"], ["friendMatches", "friendMatchesRouter"], ["pages", "pagesRouter"]] as const) {
    app.use(((await import(`../server/src/routes/${file}.ts`)) as Record<string, unknown>)[name] as never);
  }
  const server = app.listen(0);
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const tag = `web-${Date.now()}`;
  const user = async (n: string) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: `${n} Test`, createdAt: new Date() } });
    const token = signToken({ userId: u.id, email: u.email! });
    const call = async (method: string, path: string, body?: unknown) => {
      const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
      const text = await r.text();
      return { status: r.status, body: text ? JSON.parse(text) : null };
    };
    return { id: u.id, call };
  };
  const visit = (over: object = {}) => ({ place, visitDate: new Date().toISOString(), verdict: 5, vibes: [], answers: {}, withNames: [], ...over });
  const page = async (token: string, ua = "iPhone") => { const r = await fetch(`${base}/o/${token}`, { headers: { "user-agent": ua } }); return { status: r.status, html: await r.text() }; };
  const rate = async (token: string, verdict: unknown) => {
    const r = await fetch(`${base}/o/${token}/rate`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ verdict }) });
    return { status: r.status, body: await r.json() };
  };
  try {
    const ana = await user("Ana"), ben = await user("Ben"), cat = await user("Cat");
    await befriend(ana.id, ben.id);

    await t.test("rate in the browser", async () => {
      const key = `${tag}-1`;
      const sent = await ana.call("POST", `/outings/by-visit/${key}/guest-link`, { name: "Zed", place });
      const token = sent.body.url.split("/o/")[1];
      // Before Ana has saved hers there's nothing to show, and the page doesn't pretend.
      assert.equal((await rate(token, 9)).status, 400);
      assert.equal((await page(token)).html.includes("Obsessed"), true, "the five verdicts to pick from");
      await ana.call("PUT", `/visits/${key}`, visit({ withNames: ["Zed"] }));
      await ana.call("PUT", `/outings/by-visit/${key}`, { friendIds: [], guests: ["Zed"] });
      const before = await page(token);
      assert.ok(!before.html.includes('class="pair"'), "her verdict isn't in the page before you pick");
      const done = await rate(token, 4);
      assert.deepEqual([done.status, done.body.verdict, done.body.theirs], [200, 4, 5]);
      assert.deepEqual([(await rate(token, 1)).body.verdict], [4], "the first answer stands");
      assert.ok((await page(token)).html.includes('class="pair"'));
      assert.ok(!(await page(token, "Mozilla/5.0 (Linux; Android 15)")).html.includes('id="get"'), "no App Store button on Android");
      assert.equal((await rate("AAAAAAAAAAAAAAAA", 4)).status, 404);

      let mine = (await ana.call("GET", "/outings")).body.outings[0];
      assert.deepEqual(mine.guestVerdicts, [{ name: "Zed", verdict: 4 }]);
      // Joining brings it along for the app to start from, and the name isn't listed twice.
      const claimed = await cat.call("POST", `/outings/claim/${token}`);
      assert.deepEqual([claimed.body.yourVerdict, claimed.body.outing.yourVerdict], [4, 4]);
      assert.equal((await cat.call("GET", "/outings")).body.invites[0].yourVerdict, 4);
      mine = (await ana.call("GET", `/outings/${mine.id}`)).body.outing;
      assert.equal(mine.guestVerdicts, undefined);
      assert.deepEqual([mine.people[0].was, mine.people[0].rated, mine.people[0].verdict], ["Zed", false, undefined]);
      assert.equal((await rate(token, 2)).status, 404, "used up");
    });

    await t.test("sealed until you've rated", async () => {
      const key = `${tag}-2`, bar = { ...place, key: "I2", applePlaceId: "I2", name: "Galaxy Bar" };
      const id = (await ana.call("PUT", `/visits/${key}`, visit({ place: bar }))).body.visit.id;
      const other = (await ana.call("PUT", `/visits/${tag}-alone`, visit({ place: { ...bar, key: "I3", applePlaceId: "I3", name: "Mirzam" } }))).body.visit.id;
      const outingId = (await ana.call("PUT", `/outings/by-visit/${key}`, { friendIds: [ben.id] })).body.outing.id;
      const seen = async () => {
        const [feed, profile, take, city] = await Promise.all([
          ben.call("GET", "/feed"), ben.call("GET", `/friends/${ana.id}/profile`), ben.call("GET", `/friends/${ana.id}/visits/${id}`), ben.call("GET", "/friends/city?city=Dubai&country=AE"),
        ]);
        const on = (rows: { visitId: string; sealed?: boolean }[], v: string) => rows.find((r) => r.visitId === v)?.sealed ?? false;
        return {
          feed: on(feed.body.items, id), alone: on(feed.body.items, other), profile: on(profile.body.visits, id), take: take.body.visit.sealed ?? false,
          favourite: profile.body.favourites.some((p: { name: string }) => p.name === "Galaxy Bar"), city: JSON.stringify(city.body.places).includes("Galaxy Bar"),
          still: JSON.stringify(city.body.places).includes("Mirzam"),
        };
      };
      const shut = { feed: true, alone: false, profile: true, take: true, favourite: false, city: false, still: true };
      const open = { feed: false, alone: false, profile: false, take: false, favourite: true, city: true, still: true };
      assert.deepEqual(await seen(), shut);
      const invite = (await ben.call("GET", `/outings/${outingId}`)).body.outing;
      assert.deepEqual([invite.people[0].rated, invite.people[0].verdict], [true, undefined]);
      // A week without an answer ends it.
      const member = { where: { outingId_userId: { outingId, userId: ben.id } } };
      await prisma.outingMember.update({ ...member, data: { createdAt: new Date(Date.now() - 8 * 86_400_000) } });
      assert.deepEqual(await seen(), open);
      await prisma.outingMember.update({ ...member, data: { createdAt: new Date() } });
      assert.deepEqual(await seen(), shut);
      // So does rating it.
      await ben.call("PUT", `/visits/${tag}-ben2`, visit({ place: bar, verdict: 3, outingId }));
      assert.deepEqual(await seen(), open);
      assert.equal((await ben.call("GET", `/outings/${outingId}`)).body.outing.people[0].verdict, 5);
    });

    await t.test("because of you, only when it was", async () => {
      const spot = (n: number) => ({ ...place, key: `B${n}`, applePlaceId: `B${n}`, name: `Because ${n}x` });
      const told: string[] = [];
      const push = async (to: string, a: unknown) => { told.push(`${to === ana.id ? "ana" : to}: ${(a as (l: string) => { title: string })("en").title}`); return true; };
      const later = () => tellLed(Date.now() + TELL_AFTER_MS + 60_000, push as never);
      const seenRows = async (n: number) => { for (let i = 0; i < 50 && (await prisma.takeSeen.count({ where: { viewerId: ben.id } })) < n; i++) await new Promise((r) => setTimeout(r, 20)); };
      const settle = () => new Promise((r) => setTimeout(r, 150));
      const ids: string[] = [];
      for (const n of [1, 2, 3, 4, 5, 6]) ids.push((await ana.call("PUT", `/visits/${tag}-b${n}`, visit({ place: spot(n), verdict: n === 6 ? 2 : 5 }))).body.visit.id);
      const before = await prisma.takeSeen.count({ where: { viewerId: ben.id } });
      // Ben had already been to 5. He opens every take but 2.
      await ben.call("PUT", `/visits/${tag}-c5old`, visit({ place: spot(5), visitDate: "2026-01-02T09:00:00.000Z" }));
      for (const n of [1, 3, 4, 5, 6]) await ben.call("GET", `/friends/${ana.id}/visits/${ids[n - 1]}`);
      await seenRows(before + 4);
      await ben.call("PUT", `/visits/${tag}-c1`, visit({ place: spot(1) }));
      await ben.call("PUT", `/visits/${tag}-c2`, visit({ place: spot(2) }));                 // never opened it
      await ben.call("PUT", `/visits/${tag}-c3`, visit({ place: spot(3), verdict: 3 }));      // went, didn't love it
      await ben.call("PUT", `/visits/${tag}-c4`, visit({ place: spot(4) }));                  // loved it, then Just me
      await ben.call("PUT", `/visits/${tag}-c5`, visit({ place: spot(5) }));
      await ben.call("PUT", `/visits/${tag}-c6`, visit({ place: spot(6) }));                  // Ana didn't like it
      await settle();
      assert.equal(await tellLed(Date.now(), push as never), 0, "not straight away");
      await ben.call("PUT", `/visits/${tag}-c4`, visit({ place: spot(4), justMe: true }));
      await settle();
      assert.equal(await later(), 1);
      assert.deepEqual(told, ["ana: Ben loved Because 1x, thanks to you"]);
      assert.equal(await later(), 0, "once");
      const list = (await ana.call("GET", "/because-of-you")).body;
      assert.deepEqual([list.count, list.items[0].place.name, list.items[0].friend.id], [1, "Because 1x", ben.id]);
      assert.equal((await ana.call("GET", "/me")).body.user.ledCount, 1);
      const activity = async (q: string) => (await ana.call("GET", `/activity${q}`)).body.items.filter((i: { kind: string }) => i.kind === "because").length;
      assert.deepEqual([await activity(""), await activity("?because=1")], [0, 1]);
      // Hiding his visits takes it off her page; so does Just me.
      await ben.call("PATCH", "/me", { shareVisits: false });
      assert.equal((await ana.call("GET", "/because-of-you")).body.count, 0);
      await ben.call("PATCH", "/me", { shareVisits: true });
      await ben.call("PUT", `/visits/${tag}-c1`, visit({ place: spot(1), justMe: true }));
      await settle();
      assert.equal((await ana.call("GET", "/because-of-you")).body.count, 0);

      // Went together after all: tagged in between, so nobody's told.
      const last = spot(7);
      const anas = (await ana.call("PUT", `/visits/${tag}-b7`, visit({ place: last }))).body.visit.id;
      const n = await prisma.takeSeen.count({ where: { viewerId: ben.id } });
      await ben.call("GET", `/friends/${ana.id}/visits/${anas}`);
      await seenRows(n + 1);
      await ben.call("PUT", `/visits/${tag}-c7`, visit({ place: last }));
      await ben.call("PUT", `/outings/by-visit/${tag}-c7`, { friendIds: [ana.id] });
      await settle();
      assert.equal(await prisma.ledTo.count({ where: { ownerId: ana.id, toldAt: null } }), 1);
      assert.equal(await later(), 0);
    });
  } finally {
    await prisma.outing.deleteMany({ where: { members: { some: { user: { email: { startsWith: tag } } } } } });
    await prisma.outingGuest.deleteMany({ where: { invitedById: { in: (await prisma.user.findMany({ where: { email: { startsWith: tag } }, select: { id: true } })).map((u) => u.id) } } });
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    server.close();
    await prisma.$disconnect();
  }
});
