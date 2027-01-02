import assert from "node:assert/strict";
import test from "node:test";
import type { AddressInfo } from "node:net";

// The page someone at the table gets without the app, verdicts kept sealed until you've rated, and "because of you", through the real routes.
// Skipped without a database; CI has one.
const place = { key: "I1", name: "Orto", experience: "coffee", city: "Dubai", country: "AE", lat: 25.2, lng: 55.25, applePlaceId: "I1" };

test("the guest page, sealed verdicts and because of you", { skip: !process.env.DATABASE_URL }, async (t) => {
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
  try {
    const ana = await user("Ana"), ben = await user("Ben"), cat = await user("Cat");
    await befriend(ana.id, ben.id);
    for (const [u, n] of [[ana, 1], [ben, 2]] as const) await prisma.user.update({ where: { id: u.id }, data: { friendCode: `T${Date.now().toString(36).toUpperCase()}${n}` } });

    await t.test("the page sends you to the app, and the visit comes along", async () => {
      const key = `${tag}-1`;
      const sent = await ana.call("POST", `/outings/by-visit/${key}/guest-link`, { name: "Zed", place });
      const token = sent.body.url.split("/o/")[1], android = "Mozilla/5.0 (Linux; Android 15)";
      // Not saved yet: who and where, no day, and nothing about a rating that isn't there.
      const early = (await page(token)).html;
      assert.ok(early.includes("Orto") && !early.includes("<dt>When</dt>") && !early.includes("has rated it"));
      await ana.call("PUT", `/visits/${key}`, visit({ withNames: ["Zed"] }));
      const bill = { currency: "AED", total: 100, mode: "even", parts: [{ userId: ana.id }, { name: "Zed" }] };
      await ana.call("PUT", `/outings/by-visit/${key}`, { friendIds: [], guests: ["Zed"], bill });
      let html = (await page(token)).html;
      assert.ok(html.includes("<dt>When</dt>") && html.includes("has rated it") && html.includes('id="get"'));
      assert.ok(!html.includes("Obsessed") && !html.includes("<form"), "her verdict stays in the app, and so does yours");
      assert.match(html, /<dt>Your share<\/dt><dd>50\.00 AED/);
      const { id } = await prisma.outing.findFirstOrThrow({ where: { creatorId: ana.id } });
      await prisma.outing.update({ where: { id }, data: { paidBy: `u:${ana.id}` } });
      html = (await page(token)).html;
      assert.match(html, /<dt>You owe Ana<\/dt><dd>50\.00 AED/);
      // What a chat app draws from the link: no day, no money.
      const preview = [...html.matchAll(/<meta property="og:[^>]*>/g)].join("");
      assert.ok(!preview.includes("AED") && !/day \d/.test(preview));
      // Android: what they owe, and no button that goes nowhere.
      const droid = (await page(token, android)).html;
      assert.ok(droid.includes("You owe Ana") && !droid.includes("apps.apple.com") && !droid.includes("tap Paste"));
      await prisma.tabMark.create({ data: { outingId: id, debtor: "n:zed", payer: `u:${ana.id}`, cents: 5000, claimed: false, batch: "b1" } });
      html = (await page(token)).html;
      assert.ok(!html.includes("You owe") && html.includes("50.00 AED<small>All settled"), "paid: nothing left to pay");
      const other = await fetch(`${base}/o/${token}/rate`, { method: "POST" });
      assert.equal(other.status, 404, "no rating in the browser");

      // The copied link, as 1.3.5's first screen reads it: an invite with the link's token as its key.
      const copied = /var link="([^"]+)"/.exec(html)![1];
      const old = /https?:\/\/\S+\/invite\/([A-Za-z0-9]+)\?k=([A-Za-z0-9_-]{16})/.exec(copied)!, now = /https?:\/\/[^\s/]+\/o\/([A-Za-z0-9_-]{16})(?![A-Za-z0-9_-])/.exec(copied)!;
      assert.deepEqual([old[2], now[1]], [token, token]);
      const back = await fetch(copied, { redirect: "manual" });
      assert.deepEqual([back.status, back.headers.get("location")], [302, `/o/${token}`]);
      // Somebody who rated on the page while it still took ratings keeps that.
      await prisma.outingGuest.update({ where: { token }, data: { verdict: 4 } });
      let mine = (await ana.call("GET", "/outings")).body.outings[0];
      assert.deepEqual(mine.guestVerdicts, [{ name: "Zed", verdict: 4 }]);
      const joined = await cat.call("POST", "/friends/invite", { code: old[1], key: old[2] });
      assert.deepEqual([joined.status, joined.body.status, joined.body.friend.id], [200, "friends", ana.id]);
      const invite = (await cat.call("GET", "/outings")).body.invites[0];
      assert.deepEqual([invite.id, invite.yourVerdict], [id, 4], "the visit is there to say yes to");
      assert.equal((await cat.call("POST", `/outings/claim/${token}`)).status, 200, "the same person again is fine");
      mine = (await ana.call("GET", `/outings/${mine.id}`)).body.outing;
      assert.equal(mine.guestVerdicts, undefined);
      assert.deepEqual([mine.people[0].was, mine.people[0].rated, mine.people[0].verdict], ["Zed", false, undefined]);
      // Used: nobody else gets in with it, as a link or as an invite's key, and the page says so.
      const dan = await user("Dan");
      assert.equal((await dan.call("POST", "/friends/invite", { code: old[1], key: old[2] })).body.status, "requested", "a used one is an ordinary request");
      assert.equal((await dan.call("GET", "/friends")).body.friends.length, 0);
      assert.equal((await dan.call("GET", "/outings")).body.invites.length, 0);
      const used = await page(token);
      assert.ok(used.status === 410 && used.html.includes("been opened") && used.html.includes(`yournextspot://outing/${token}`), "whoever used it can still get to the visit");
      // Somebody else's code with that key is an ordinary request, not a way in.
      const { friendCode: code } = await prisma.user.findUniqueOrThrow({ where: { id: ben.id } });
      assert.equal((await dan.call("POST", "/friends/invite", { code, key: old[2] })).body.status, "requested");
    });

    await t.test("no alert says it until you've rated, and the visit does at once", async () => {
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
      // Marked for apps up to 1.3.6 and for alerts; it counts on her page all the same.
      const shut = { feed: true, alone: false, profile: true, take: true, favourite: true, city: false, still: true };
      const open = { feed: false, alone: false, profile: false, take: false, favourite: true, city: true, still: true };
      assert.deepEqual(await seen(), shut);
      const invite = (await ben.call("GET", `/outings/${outingId}`)).body.outing;
      assert.deepEqual([invite.people[0].rated, invite.people[0].verdict], [true, 5], "asked, not answered: her rating is there");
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
