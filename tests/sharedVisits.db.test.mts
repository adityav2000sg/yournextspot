import assert from "node:assert/strict";
import test from "node:test";

// Shared visits the way two people use them, over the real routes: everything Boss found broken on 28 December 2026.
// Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;

type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { outingsRouter } = await import("../server/src/routes/outings.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/native", nativeRouter);
  app.use("/native", outingsRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/native`;
  const tag = `shared-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;

  const join = async (name: string) => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name.replace(/\W/g, "")}@example.com`, displayName: name } });
    const token = signToken({ userId: user.id, email: user.email! });
    const call = async (method: string, path: string, body?: unknown, expected = 200): Promise<Json> => {
      const res = await fetch(base + path, {
        method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      const text = await res.text();
      assert.equal(res.status, expected, `${method} ${path}: ${res.status} ${text}`);
      return text ? JSON.parse(text) : {};
    };
    const key = (n: string) => `${tag}-${n}`;
    return {
      id: user.id, key,
      log: (n: string, over: Json = {}, expected = 200) => call("PUT", `/visits/${key(n)}`, { place: cafe, visitDate: day, verdict: 4, ...over }, expected),
      tag: (n: string, body: Json, expected = 200) => call("PUT", `/outings/by-visit/${key(n)}`, body, expected),
      visits: async () => (await call("GET", "/visits")).visits as Json[],
      waiting: async () => (await call("GET", "/outings")) as { invites: Json[]; outings: Json[] },
      call,
    };
  };
  const befriend = (a: { id: string }, b: { id: string }) => prisma.friendship.create({ data: { requesterId: a.id, addresseeId: b.id, status: "accepted" } });
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    const ids = (await prisma.user.findMany({ where: { email: { startsWith: tag } }, select: { id: true } })).map((u) => u.id);
    await prisma.outing.deleteMany({ where: { creatorId: { in: ids } } });
    await prisma.user.deleteMany({ where: { id: { in: ids } } });
  };
  return { prisma, join, befriend, done };
}

const day = "2026-12-28T09:00:00.000Z";
const nextDay = "2026-12-29T09:00:00.000Z";
const cafe = { key: "I1", name: "Orto", experience: "coffee", cuisine: "Brunch", city: "Dubai", country: "AE", lat: 25.2, lng: 55.25, applePlaceId: "I1" };

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

test("two people, one visit: yes first, rating second, each person once", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao");
    await t.befriend(a, b);
    await a.log("a1", { withNames: ["Anousha"] });
    // The app also sends the friend's first name as a guest: still one Anousha.
    const { outing } = await a.tag("a1", { friendIds: [b.id], guests: ["Anousha", "anousha rao", "Aditya"] });
    assert.deepEqual(outing.people.map((p: Json) => p.name), ["Anousha Rao"]);
    assert.deepEqual(outing.guests, []);
    // Already linked, so it isn't suggested again.
    assert.deepEqual((await a.call("GET", "/outings/suggestions")).suggestions, []);

    const [invite] = (await b.waiting()).invites;
    assert.equal(invite.invitedBy.name, "Aditya Vaidya");
    assert.deepEqual(invite.people.map((p: Json) => p.id), [a.id]);
    assert.equal(invite.place.experience, "coffee");
    assert.equal(invite.you.accepted, false);
    // Yes: remembered, sent twice is fine, and it isn't in the Passport until it's rated.
    for (let i = 0; i < 2; i++) assert.equal((await b.call("POST", `/outings/${outing.id}/accept`)).outing.you.accepted, true);
    assert.equal((await b.visits()).length, 0);
    // Then the rating.
    await b.log("b1", { verdict: 5, outingId: outing.id });
    const after = await b.waiting();
    assert.equal(after.invites.length, 0);
    assert.equal(after.outings.length, 1);
    assert.deepEqual(after.outings[0].people.map((p: Json) => [p.id, p.verdict]), [[a.id, 4]]);
    // Each still has one visit, with their own rating.
    const [av, bv] = [await a.visits(), await b.visits()];
    assert.deepEqual([av.length, av[0].verdict, bv.length, bv[0].verdict], [1, 4, 1, 5]);
    // Saving again (the app replays after being offline) changes nothing.
    await b.log("b1", { verdict: 5, outingId: outing.id });
    await a.tag("a1", { friendIds: [b.id], guests: ["Anousha"] });
    assert.equal((await b.visits()).length, 1);
    assert.equal((await a.waiting()).outings[0].people.length, 1);
  } finally { await t.done(); }
});

test("a first tag isn't a change; what changes after it is", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao"), c = await t.join("Priya Shah");
    await t.befriend(a, b); await t.befriend(a, c);
    await a.log("a1");
    const bill = (mine: number) => ({ currency: "AED", total: 100, mode: "percent", parts: [{ userId: a.id, value: mine }, { userId: b.id, value: 100 - mine }] });
    const { outing } = await a.tag("a1", { friendIds: [b.id], guests: ["Sam"], bill: bill(50) });
    assert.equal(outing.edited, null);
    assert.equal((await b.waiting()).invites[0].edited, null);
    await b.log("b1", { outingId: outing.id });
    await a.tag("a1", { friendIds: [b.id], guests: ["Sam"], bill: bill(30) });
    const edited = (await b.waiting()).outings[0].edited;
    assert.deepEqual([edited.by.id, edited.what], [a.id, ["bill"]]);
    // Someone tagged later is told nothing about the change that tagged them; the others hear who came.
    await a.tag("a1", { friendIds: [b.id, c.id], guests: ["Sam"], bill: bill(30) });
    assert.deepEqual((await b.waiting()).outings[0].edited.what, ["who"]);
    assert.equal((await c.waiting()).invites[0].edited, null);
    // The day moved before a tag isn't news either.
    await a.log("a2", { place: { ...cafe, key: "k2", applePlaceId: "k2" } });
    await a.tag("a2", { bill: { currency: "AED", total: 10, mode: "even", parts: [{ userId: a.id }] } });
    await a.log("a2", { place: { ...cafe, key: "k2", applePlaceId: "k2" }, visitDate: nextDay });
    await a.tag("a2", { friendIds: [b.id] });
    assert.equal((await b.waiting()).invites[0].edited, null);
  } finally { await t.done(); }
});

test("already logged it yourself: yes links the two, nothing is logged twice", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao");
    await t.befriend(a, b);
    await b.log("b1", { verdict: 5, place: { ...cafe, key: "other", applePlaceId: null, experience: "restaurant" } });
    await a.log("a1");
    const { outing } = await a.tag("a1", { friendIds: [b.id] });
    const [invite] = (await b.waiting()).invites;
    assert.equal(invite.yourMatch, b.key("b1"));
    await b.log("b1", { verdict: 5, place: { ...cafe, key: "other", applePlaceId: null, experience: "restaurant" }, outingId: outing.id });
    const mine = await b.visits();
    assert.equal(mine.length, 1);
    assert.equal(mine[0].verdict, 5);
    assert.equal((await b.waiting()).invites.length, 0);
    assert.equal((await a.visits())[0].place.experience, "coffee");
  } finally { await t.done(); }
});

test("a café stays a café whoever changes the day or the time, and so does a bar", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao");
    await t.befriend(a, b);
    for (const kind of ["coffee", "bar"]) {
      const n = (x: string) => `${x}-${kind}`;
      const place = { ...cafe, key: kind, applePlaceId: kind, experience: kind };
      const theirs = { ...place, experience: "restaurant" };
      await a.log(n("a"), { place });
      const { outing } = await a.tag(n("a"), { friendIds: [b.id] });
      await b.log(n("b"), { place: theirs, verdict: 2, outingId: outing.id });
      const kinds = async () => [
        (await a.visits()).find((v) => v.clientKey === a.key(n("a")))!, (await b.visits()).find((v) => v.clientKey === b.key(n("b")))!,
      ].map((v) => [v.place.experience, v.verdict, new Date(v.visitDate).toISOString(), v.moment ?? null]);
      assert.deepEqual(await kinds(), [[kind, 4, day, null], ["restaurant", 2, day, null]]);
      await b.log(n("b"), { place: theirs, verdict: 2, visitDate: nextDay });
      assert.deepEqual(await kinds(), [[kind, 4, nextDay, null], ["restaurant", 2, nextDay, null]]);
      await a.log(n("a"), { place, visitDate: nextDay, moment: "dinner" });
      assert.deepEqual(await kinds(), [[kind, 4, nextDay, "dinner"], ["restaurant", 2, nextDay, "dinner"]]);
    }
  } finally { await t.done(); }
});

test("the bill: 30% leaves 70%, it stays saved for both, and it has to add up", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao");
    await t.befriend(a, b);
    await a.log("a1");
    const bill = (mode: string, parts: Json[], total: number | undefined = 200) => ({ currency: "AED", total, mode, parts });
    const thirty = bill("percent", [{ userId: a.id, value: 30 }, { userId: b.id, value: 70 }]);
    const { outing } = await a.tag("a1", { friendIds: [b.id], bill: thirty });
    assert.equal(outing.yourShare, 60);
    // Whoever was asked sees the bill with everything else, before answering too.
    assert.equal((await b.waiting()).invites[0].bill.total, 200);
    await b.log("b1", { outingId: outing.id });
    assert.equal((await b.waiting()).outings[0].yourShare, 140);
    // Saving the visit again, and tagging with no bill in the message, both keep the split.
    await a.log("a1", { verdict: 5 });
    await a.tag("a1", { friendIds: [b.id] });
    assert.deepEqual((await a.waiting()).outings[0].bill, thirty);
    // By amount, changed by the friend.
    await b.tag("b1", { friendIds: [a.id], bill: bill("amount", [{ userId: a.id, value: 45.5 }, { userId: b.id, value: 154.5 }]) });
    assert.equal((await a.waiting()).outings[0].yourShare, 45.5);
    // Wrong sums, no total and the same person twice are refused, and the saved one stands.
    await a.tag("a1", { friendIds: [b.id], bill: bill("percent", [{ userId: a.id, value: 30 }, { userId: b.id, value: 50 }]) }, 400);
    await a.tag("a1", { friendIds: [b.id], bill: { ...thirty, total: undefined } }, 400);
    await a.tag("a1", { friendIds: [b.id], bill: bill("percent", [{ userId: a.id, value: 30 }, { userId: a.id, value: 70 }]) }, 400);
    assert.equal((await a.waiting()).outings[0].yourShare, 45.5);
    await a.tag("a1", { friendIds: [b.id], takenOff: [], namesOff: [], clearBill: true });
    assert.equal((await b.waiting()).outings[0].bill, null);
  } finally { await t.done(); }
});

test("a bill saved by an older app that names people is still theirs", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Ong"), b = await t.join("Ben Tan");
    await t.befriend(a, b);
    await a.log("a1");
    const o = (await a.tag("a1", { friendIds: [b.id] })).outing;
    await b.log("b1", { outingId: o.id });
    for (const [name, mine] of [["Ana", 38], ["Ana Ong", 41]] as const) {
      const bill = { currency: "S$", total: 100, mode: "percent", parts: [{ userId: b.id, value: 100 - mine }, { name, value: mine }] };
      await b.tag("b1", { friendIds: [a.id], bill });
      const hers = (await a.waiting()).outings[0];
      assert.equal(hers.yourShare, mine);
      assert.deepEqual(hers.shares.map((s: Json) => s.userId).sort(), [a.id, b.id].sort());
      assert.equal((await b.waiting()).outings[0].yourShare, 100 - mine);
    }
  } finally { await t.done(); }
});

test("someone not on Chili: a name in the split, a link, then a person, once", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao");
    await t.befriend(a, b);
    await a.log("a1", { withNames: ["sam", "Anousha Rao"], note: "Late" });
    const parts = [{ userId: a.id, value: 30 }, { userId: b.id, value: 30 }, { name: "Sam", value: 40 }];
    const bill = { currency: "AED", total: 100, mode: "percent", parts };
    const { outing } = await a.tag("a1", { friendIds: [b.id], guests: ["Sam"], bill });
    assert.deepEqual(outing.guests, ["Sam"]);
    const link = await a.call("POST", `/outings/by-visit/${a.key("a1")}/guest-link`, { name: "Sam" });
    assert.equal((await a.call("POST", `/outings/by-visit/${a.key("a1")}/guest-link`, { name: "sam" })).url, link.url);
    const sam = await t.join("Samuel Okoro");
    const token = link.url.split("/").pop();
    const claimed = await sam.call("POST", `/outings/claim/${token}`);
    assert.equal(claimed.outing.you.accepted, true);
    const own = (await a.visits())[0];
    assert.deepEqual([own.withNames, own.note], [["Anousha Rao", "Samuel Okoro"], "Late"], "the typed name is the person on the sender's own visit too");
    await sam.log("s1", { outingId: outing.id });
    assert.equal((await sam.waiting()).outings[0].yourShare, 40);
    // The sender's phone replays what it had before Sam joined: Sam stays one person, with the same share.
    const again = (await a.tag("a1", { friendIds: [b.id], guests: ["Sam"], bill })).outing;
    assert.deepEqual(again.guests, []);
    assert.deepEqual(again.people.map((p: Json) => p.name).sort(), ["Anousha Rao", "Samuel Okoro"]);
    assert.equal((await sam.waiting()).outings[0].yourShare, 40);
    const late = await t.join("Someone Else");
    await late.call("POST", `/outings/claim/${token}`, undefined, 410);
  } finally { await t.done(); }
});

test("adding to a visit from a phone that doesn't know who's on it keeps them; taking someone off still works", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Cleo"), lim = await t.join("Ana Lim"), wee = await t.join("Ana Wee"), ben = await t.join("Ben Tan");
    for (const f of [lim, wee, ben]) await t.befriend(a, f);
    await a.log("k1");
    const bill = (ids: string[]) => ({ total: 64, currency: "S$", mode: "even", parts: ids.map((userId) => ({ userId })) });
    await a.tag("k1", { friendIds: [lim.id], guests: ["Omar"], bill: bill([a.id, lim.id]), takenOff: [], namesOff: [] });
    // A fresh sign-in: the phone knows only who it's adding.
    const names = (o: Json) => o.people.map((p: Json) => p.name).sort();
    let { outing } = await a.tag("k1", { friendIds: [wee.id, ben.id], guests: ["Zoe"], takenOff: [], namesOff: [] });
    assert.deepEqual(names(outing), ["Ana Lim", "Ana Wee", "Ben Tan"]);
    assert.deepEqual(outing.guests, ["Omar", "Zoe"]);
    assert.equal(outing.bill.parts.length, 2, "no bill sent: the one there stands");
    assert.equal((await lim.waiting()).invites.length, 1, "the first friend's invitation is still there");
    // Said again after a bad connection: nothing changes.
    const at = outing.updatedAt;
    ({ outing } = await a.tag("k1", { friendIds: [wee.id, ben.id], guests: ["Zoe"], takenOff: [], namesOff: [] }));
    assert.equal(outing.updatedAt, at);
    // Taken off on the form: they go, and only they.
    ({ outing } = await a.tag("k1", { friendIds: [wee.id], guests: ["Zoe"], takenOff: [ben.id], namesOff: ["omar"] }));
    assert.deepEqual(names(outing), ["Ana Lim", "Ana Wee"]);
    assert.deepEqual(outing.guests, ["Zoe"]);
    assert.equal((await ben.waiting()).invites.length, 0);
    // Off and on again before it was sent: on.
    ({ outing } = await a.tag("k1", { friendIds: [ben.id], guests: ["Omar"], takenOff: [ben.id], namesOff: ["Omar"] }));
    assert.deepEqual(names(outing), ["Ana Lim", "Ana Wee", "Ben Tan"]);
    assert.deepEqual(outing.guests, ["Zoe", "Omar"]);
    // An app before 1.3.6 says who's left, as always.
    ({ outing } = await a.tag("k1", { friendIds: [wee.id], guests: ["Zoe"] }));
    assert.deepEqual(names(outing), ["Ana Wee"]);
    assert.deepEqual(outing.guests, ["Zoe"]);
  } finally { await t.done(); }
});

test("tidying a place from an old copy leaves the rating, the note and who came alone", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Cleo"), b = await t.join("Ben Tan");
    await t.befriend(a, b);
    await a.log("p1");
    await a.tag("p1", { friendIds: [b.id] });
    await a.log("p1", { verdict: 1, note: "Cold", withNames: ["Ben Tan", "Zoe"], visitDate: nextDay });
    await a.log("p1", { placeOnly: true, verdict: 5, withNames: [], place: { ...cafe, area: "Al Quoz", experience: "bar" } });
    const v = (await a.visits())[0];
    assert.deepEqual([v.verdict, v.note, v.withNames, v.visitDate, v.place.area, v.place.experience], [1, "Cold", ["Ben Tan", "Zoe"], nextDay, "Al Quoz", "bar"]);
    assert.ok(v.outingId);
    assert.equal((await b.waiting()).invites.length, 1);
    // Deleted on another device: tidying doesn't bring it back.
    await a.log("p2", { placeOnly: true }, 404);
    assert.equal((await a.visits()).length, 1);
  } finally { await t.done(); }
});

test("two phones, one account: an edit takes only what was changed", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Cleo"), b = await t.join("Lena Park");
    await t.befriend(a, b);
    const old = { verdict: 3, note: "", withNames: ["Lena Park", "Omar"], answers: { cost: "S$50", dish: "Eggs", _day: "2026-12-28" }, vibes: ["cosy"] };
    await a.log("e1", old);
    await a.tag("e1", { friendIds: [b.id], guests: ["Omar"], takenOff: [], namesOff: [] });
    // One phone changes the rating, the note, the cost and adds Zoe.
    await a.log("e1", { ...old, verdict: 5, note: "Best eggs", withNames: ["Lena Park", "Omar", "Zoe"], answers: { ...old.answers, cost: "S$30" },
      changed: ["verdict", "note", "withNames"], changedAnswers: ["cost"], baseNames: old.withNames });
    // The other, still on the first copy, takes Lena off, adds Ben and drops the dish.
    await a.log("e1", { ...old, withNames: ["Omar", "Ben"], answers: { cost: "S$50", _day: "2026-12-28" },
      changed: ["withNames"], changedAnswers: ["dish"], baseNames: old.withNames });
    let v = (await a.visits())[0];
    assert.deepEqual([v.verdict, v.note, v.withNames, v.answers, v.vibes], [5, "Best eggs", ["Omar", "Zoe", "Ben"], { cost: "S$30", _day: "2026-12-28" }, ["cosy"]]);
    assert.ok(v.outingId, "still shared");
    // Nothing changed, and an old day in the copy: nothing moves, here or on the shared visit.
    await a.log("e1", { ...old, visitDate: nextDay, changed: [] });
    v = (await a.visits())[0];
    assert.deepEqual([v.verdict, v.visitDate], [5, day]);
    // The day is changed: it reaches the shared visit as ever.
    await a.log("e1", { ...old, visitDate: nextDay, changed: ["visitDate"] });
    assert.equal((await b.waiting()).invites[0].visitDate, nextDay);
    // Just me takes it off the shared visit; the rest stays.
    await a.log("e1", { ...old, justMe: true, changed: ["justMe"] });
    v = (await a.visits())[0];
    assert.deepEqual([v.justMe, v.outingId, v.verdict, v.note], [true, null, 5, "Best eggs"]);
    // Not here yet (or deleted on the other phone while this one edited it): all of it is taken.
    await a.log("e2", { ...old, changed: ["note"] });
    assert.equal((await a.visits()).find((x) => x.clientKey === a.key("e2"))?.verdict, 3);
  } finally { await t.done(); }
});

test("a list changed on your other phone isn't written over", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Cleo");
    const item = (key: string) => ({ placeKey: key, place: { ...cafe, key, name: key } });
    const put = (items: string[], over: Json = {}, expected = 200) => a.call("PUT", "/lists/hit-list", { name: "Hit list", items: items.map(item), ...over }, expected);
    const keys = (l: Json) => l.items.map((i: Json) => i.placeKey);
    const first = await put(["A"], { checkVersion: true });
    const newer = await put(["B", "A"], { checkVersion: true, baseVersion: first.version });
    // The other phone still has the first copy: refused, with the latest to merge.
    const no = await put(["C", "A"], { checkVersion: true, baseVersion: first.version }, 409);
    assert.deepEqual([keys(no.list), no.list.version], [["B", "A"], newer.version]);
    assert.deepEqual(keys((await a.call("GET", "/lists")).lists[0]), ["B", "A"]);
    assert.deepEqual(keys(await put(["C", "B", "A"], { checkVersion: true, baseVersion: no.list.version })), ["C", "B", "A"]);
    // Apps before 1.3.6 don't ask for the check on their own lists.
    assert.deepEqual(keys(await put(["A"], { baseVersion: first.version })), ["A"]);
  } finally { await t.done(); }
});

test("deleting takes off only your own, a no is final, and Just me is never shared", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Anousha Rao"), stranger = await t.join("Not AFriend");
    await t.befriend(a, b);
    await a.log("a1");
    const one = (await a.tag("a1", { friendIds: [b.id, stranger.id] })).outing;
    assert.deepEqual(one.people.map((p: Json) => p.id), [b.id]);
    assert.equal((await stranger.waiting()).invites.length, 0);
    await b.log("b1", { outingId: one.id });
    await a.call("DELETE", `/visits/${a.key("a1")}`, undefined, 204);
    assert.equal((await a.visits()).length, 0);
    assert.equal((await b.visits()).length, 1);
    assert.deepEqual((await b.waiting()).outings[0].people, []);
    // Still who they went with, on their own visit.
    assert.deepEqual((await b.visits())[0].withNames, ["Aditya Vaidya"]);

    await a.log("a2", { visitDate: nextDay });
    const two = (await a.tag("a2", { friendIds: [b.id] })).outing;
    await b.call("POST", `/outings/${two.id}/decline`, undefined, 204);
    await a.tag("a2", { friendIds: [b.id] });
    assert.equal((await b.waiting()).invites.length, 0);

    await a.log("a3", { justMe: true, place: { ...cafe, key: "secret", name: "Quiet Bar", applePlaceId: "secret" } });
    await a.tag("a3", { friendIds: [b.id] }, 409);
    const feed = (await b.call("GET", "/feed")).items as Json[];
    assert.ok(feed.some((x) => x.friend.id === a.id));
    assert.ok(!feed.some((x) => x.place.name === "Quiet Bar"));
    // Turning Just me on later takes a shared visit off the table.
    await a.log("a4", { place: { ...cafe, key: "k4", applePlaceId: "k4", name: "Later Bar" } });
    await a.tag("a4", { friendIds: [b.id] });
    assert.equal((await b.waiting()).invites.length, 1);
    await a.log("a4", { justMe: true, place: { ...cafe, key: "k4", applePlaceId: "k4", name: "Later Bar" } });
    assert.equal((await b.waiting()).invites.length, 0);
  } finally { await t.done(); }
});

test("a link opened before the visit is saved: their name is on the sender's visit", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), cleo = await t.join("Cleo Ong");
    const link = await a.call("POST", `/outings/by-visit/${a.key("e1")}/guest-link`, { name: "Zed", place: { name: "Tanjong Beans" } });
    await cleo.call("POST", `/outings/claim/${link.url.split("/").pop()}`, {}, 409);
    await a.log("e1", { withNames: ["Zed"] });
    const bill = { currency: "S$", total: 81, mode: "even", parts: [{ userId: a.id }, { name: "Zed" }] };
    await a.tag("e1", { friendIds: [], guests: ["Zed"], bill, takenOff: [], namesOff: [] });
    assert.equal((await cleo.waiting()).invites.length, 1);
    assert.deepEqual((await a.visits())[0].withNames, ["Cleo Ong"]);
    // The phone logged it as Zed, and sends the visit once more (a rank, a photo) before it has heard.
    await a.log("e1", { withNames: ["Zed"] });
    assert.deepEqual((await a.visits())[0].withNames, ["Cleo Ong"]);
  } finally { await t.done(); }
});

test("a bill typed by somebody who never saw there was one doesn't replace it", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), cleo = await t.join("Cleo Ong"), ben = await t.join("Ben Ong");
    await t.befriend(a, cleo); await t.befriend(a, ben);
    await a.log("n1");
    const bill = { currency: "S$", total: 180, mode: "amount", parts: [{ userId: a.id, value: 80 }, { userId: cleo.id, value: 60 }, { userId: ben.id, value: 40 }] };
    const one = (await a.tag("n1", { friendIds: [cleo.id, ben.id], guests: [], bill, takenOff: [], namesOff: [] })).outing;
    const of = async (p: typeof a) => (await p.call("GET", `/outings/${one.id}`)).outing.bill;
    // Asked, and after saying yes: it's the same bill.
    assert.equal((await cleo.waiting()).invites[0].bill.total, 180);
    assert.equal((await cleo.call("POST", `/outings/${one.id}/accept`)).outing.bill.total, 180);
    assert.equal((await ben.waiting()).invites[0].bill.total, 180);
    // Typed without having seen it (no internet when the form opened).
    await cleo.log("c1", { outingId: one.id });
    const mine = { currency: "AED", total: 90, mode: "even", parts: [{ userId: a.id }, { userId: cleo.id }, { userId: ben.id }] };
    const sent = { friendIds: [a.id, ben.id], guests: [], bill: mine, newBill: true, takenOff: [], namesOff: [] };
    assert.equal((await cleo.tag("c1", sent)).billKept, true);
    assert.equal((await of(a)).total, 180); assert.equal((await of(cleo)).total, 180);
    // Seen, and changed on purpose.
    assert.equal((await cleo.tag("c1", { ...sent, newBill: undefined })).billKept, undefined);
    assert.equal((await of(a)).total, 90);
    // No bill yet: the first one goes on, and the same one sent again is fine.
    await a.log("n2", { visitDate: nextDay });
    const two = (await a.tag("n2", { friendIds: [cleo.id], guests: [], takenOff: [], namesOff: [] })).outing;
    await cleo.log("c2", { outingId: two.id, visitDate: nextDay });
    const first = { ...sent, friendIds: [a.id], bill: { ...mine, parts: [{ userId: a.id }, { userId: cleo.id }] } };
    for (let i = 0; i < 2; i++) { const r = await cleo.tag("c2", first); assert.equal(r.billKept, undefined); assert.equal(r.outing.bill.total, 90); }
  } finally { await t.done(); }
});

test("an app before 1.3.6 sending its old bill again doesn't undo a friend's newer one", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), cleo = await t.join("Cleo Ong");
    await t.befriend(a, cleo);
    const bill = (c: number, n: number) => ({ currency: "S$", total: c + n, mode: "amount", parts: [{ userId: cleo.id, value: c }, { userId: a.id, value: n }] });
    const old = { friendIds: [a.id], guests: [] };
    const now = { takenOff: [], namesOff: [] };
    await cleo.log("o1");
    const one = (await cleo.tag("o1", { ...old, bill: bill(30, 60) })).outing;
    await a.log("o2", { outingId: one.id });
    const total = async () => (await a.call("GET", `/outings/${one.id}`)).outing.shares.find((s: Json) => s.userId === cleo.id)?.amount;
    // Ana puts it right on 1.3.6. Cleo's older app only changes a rating, and sends its bill along, in any order.
    await a.tag("o2", { friendIds: [cleo.id], guests: [], bill: bill(70, 20), ...now });
    await cleo.tag("o1", { ...old, bill: { ...bill(30, 60), parts: [...bill(30, 60).parts].reverse() } });
    assert.equal(await total(), 70);
    // Really changed there: that counts, and so does putting the first one back after it.
    await cleo.tag("o1", { ...old, bill: bill(50, 40) });
    assert.equal(await total(), 50);
    await cleo.tag("o1", { ...old, bill: bill(30, 60) });
    assert.equal(await total(), 30);
    // From 1.3.6 a bill is only sent when it was changed, so the same one twice is meant.
    await a.tag("o2", { friendIds: [cleo.id], guests: [], bill: bill(50, 40), ...now });
    await cleo.tag("o1", { ...old, bill: bill(30, 60), ...now });
    assert.equal(await total(), 30);
  } finally { await t.done(); }
});

test("just mine on an app before 1.3.6 leaves the bill for a friend who rated it", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Ong"), b = await t.join("Ben Tan");
    await t.befriend(a, b);
    const split = { currency: "S$", total: 90, mode: "even", parts: [{ userId: a.id }, { userId: b.id }] };
    await a.log("a1");
    const o = (await a.tag("a1", { friendIds: [b.id], bill: split })).outing;
    // Nobody else in it yet: hers to take off.
    assert.equal((await a.tag("a1", { friendIds: [b.id], clearBill: true })).outing.bill, null);
    await a.tag("a1", { friendIds: [b.id], bill: split });
    await b.log("b1", { outingId: o.id });
    assert.equal((await a.tag("a1", { friendIds: [b.id], clearBill: true })).outing.bill.total, 90);
    assert.equal((await b.waiting()).outings[0].yourShare, 45);
    // From 1.3.6 it's only sent when it's meant for everyone (Undo of adding one).
    assert.equal((await a.tag("a1", { friendIds: [b.id], takenOff: [], namesOff: [], clearBill: true })).outing.bill, null);
  } finally { await t.done(); }
});

test("your part of a bill keeps the table's total beside it, so it goes on following the bill", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee");
    await a.log("p1", { answers: { _day: "2026-12-29" } });
    // The phone worked out S$60 of S$90 by itself and never sent it. Now the split is changed: only `cost` is new to it.
    await a.log("p1", { answers: { _day: "2026-12-29", cost: "S$20", costTable: "S$90" }, changed: [], changedAnswers: ["cost"] });
    const answers = async () => (await a.visits())[0].answers;
    assert.deepEqual(await answers(), { _day: "2026-12-29", cost: "S$20", costTable: "S$90" });
    // An amount typed for yourself after that has no table to it.
    await a.log("p1", { answers: { _day: "2026-12-29", cost: "S$25" }, changed: [], changedAnswers: ["cost"] });
    assert.deepEqual(await answers(), { _day: "2026-12-29", cost: "S$25" });
    // Something else changed: neither is touched.
    await a.log("p1", { answers: { _day: "2026-12-29", order: "Noodles" }, changed: [], changedAnswers: ["order"] });
    assert.equal((await answers()).cost, "S$25");
  } finally { await t.done(); }
});

test("a block ends the invitations between two people, so an unblock doesn't bring them back", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Cleo Ang"), b = await t.join("Kim Lee"), c = await t.join("Dev Rao");
    await t.befriend(a, b); await t.befriend(a, c);
    await a.log("a1");
    await a.tag("a1", { friendIds: [b.id, c.id] });
    assert.equal((await b.waiting()).invites.length, 1);
    await a.call("POST", `/blocks/${b.id}`, undefined, 204);
    assert.equal((await b.waiting()).invites.length, 0);
    await a.call("DELETE", `/blocks/${b.id}`, undefined, 204);
    assert.equal((await b.waiting()).invites.length, 0);
    // Somebody else's invitation to the same visit isn't touched.
    assert.equal((await c.waiting()).invites.length, 1);
  } finally { await t.done(); }
});
