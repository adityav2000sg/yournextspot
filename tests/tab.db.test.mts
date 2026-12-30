import assert from "node:assert/strict";
import test from "node:test";

// The tab the way two people use it, over the real routes, and the web page for somebody without Chili.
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
  const { tabPages, tabRouter } = await import("../server/src/routes/tab.ts");
  app.use("/native", tabRouter);
  app.use("/", tabPages);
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
  const page = async (path: string, method = "GET") => { const r = await fetch(base.replace("/native", "") + path, { method }); return { status: r.status, text: await r.text() }; };
  return { prisma, join, befriend, done, page };
}

const day = "2026-12-28T09:00:00.000Z";
const cafe = { key: "I1", name: "Orto", experience: "coffee", cuisine: "Brunch", city: "Singapore", country: "SG", lat: 25.2, lng: 55.25, applePlaceId: "I1" };

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

const even = (total: number, ...parts: Json[]) => ({ currency: "S$", total, mode: "even", parts });

test("two dinners, one number, and only whoever is owed can say it's paid", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Priya Shah"), c = await t.join("Sam Lee");
    await t.befriend(a, b);
    await a.log("one"); await a.log("two", { place: { ...cafe, key: "I2", applePlaceId: "I2", name: "Atlas" } });
    const one = (await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(100, { userId: a.id }, { userId: b.id }) })).outing;
    const two = (await a.tag("two", { friendIds: [b.id], takenOff: [], bill: even(30, { userId: a.id }, { userId: b.id }) })).outing;
    assert.equal(one.paidBy, undefined);
    assert.deepEqual((await a.call("GET", "/tab")).people, [], "Nobody's said who paid");

    await a.call("PUT", `/outings/${one.id}/payer`, { who: `u:${a.id}` });
    await a.call("PUT", `/outings/${two.id}/payer`, { who: `u:${b.id}` });
    await a.call("PUT", `/outings/${two.id}/payer`, { who: `u:${c.id}` }, 400);
    await c.call("PUT", `/outings/${two.id}/payer`, { who: null }, 404);
    let tab = await a.call("GET", "/tab");
    assert.equal(tab.people.length, 1); assert.equal(tab.people[0].name, "Priya Shah");
    assert.deepEqual(tab.people[0].totals.map((x: Json) => [x.currency, x.amount]), [["S$", 35]]);
    // She hasn't said she was there, so it isn't on hers yet.
    assert.deepEqual((await b.call("GET", "/tab")).people, []);
    await b.log("one-b", { outingId: one.id }); await b.log("two-b", { outingId: two.id, place: { ...cafe, key: "I2", applePlaceId: "I2", name: "Atlas" } });
    assert.equal((await b.call("GET", "/tab")).people[0].totals[0].amount, -35);
    assert.deepEqual((await c.call("GET", "/tab")).people, []);

    // Priya says she's paid: still owed until Aditya agrees.
    const said = await b.call("POST", "/tab/settle", { with: `u:${a.id}` });
    assert.equal(said.claimed, true);
    tab = await a.call("GET", "/tab");
    assert.equal(tab.people[0].claimed, true); assert.equal(tab.people[0].totals[0].amount, 35);
    // She can't tick her own share off on the bill either.
    await b.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: true });
    assert.deepEqual((await a.call("GET", `/outings/${one.id}`)).outing.paid, []);
    assert.deepEqual((await a.call("GET", `/outings/${one.id}`)).outing.claimed, [`u:${b.id}`]);
    const yes = await a.call("POST", "/tab/settle", { with: `u:${b.id}` });
    assert.equal(yes.claimed, false);
    tab = await a.call("GET", "/tab");
    assert.deepEqual(tab.people[0].totals, []); assert.ok(tab.people[0].settledAt); assert.equal(tab.people[0].bills.length, 2);
    // Somebody else's undo does nothing; his takes it all back.
    assert.equal((await b.call("POST", "/tab/undo", { batch: yes.batch })).undone, 0);
    assert.equal((await a.call("POST", "/tab/undo", { batch: yes.batch })).undone, 2);
    assert.equal((await a.call("GET", "/tab")).people[0].totals[0].amount, 35);

    // Ticked on the bill, then the bill goes up: only the difference is left. An app that resends the bill keeps who paid.
    await a.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: true });
    await b.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: false });
    assert.deepEqual((await b.call("GET", `/outings/${one.id}`)).outing.paid, [`u:${b.id}`], "She took back his tick");
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(120, { userId: a.id }, { userId: b.id }) });
    assert.equal((await a.call("GET", "/tab")).people[0].bills.find((x: Json) => x.outingId === one.id).left, 10);

    // The first tab opened stays the free one.
    assert.equal((await a.call("POST", "/tab/free", { with: `u:${b.id}` })).free, `u:${b.id}`);
    assert.equal((await a.call("POST", "/tab/free", { with: `u:${c.id}` })).free, `u:${b.id}`);
  } finally { await t.done(); }
});

test("a friend without Chili: a page, a claim, and the same person once they join", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), z = await t.join("Arjun Mehta");
    await a.log("one");
    const o = (await a.tag("one", { friendIds: [], guests: ["Arjun <b>"], takenOff: [], bill: even(80, { userId: a.id }, { name: "Arjun <b>" }) })).outing;
    await a.call("POST", "/tab/link", { with: "n:arjun <b>" }, 404);
    await a.call("PUT", `/outings/${o.id}/payer`, { who: `u:${a.id}` });
    const url = (await a.call("POST", "/tab/link", { with: "n:arjun <b>" })).url as string;
    assert.equal((await a.call("POST", "/tab/link", { with: "n:arjun <b>" })).url, url);
    const path = new URL(url).pathname;
    const p = await t.page(path);
    assert.equal(p.status, 200); assert.match(p.text, /S\$40\.00/); assert.match(p.text, /I've paid Aditya/); assert.ok(!p.text.includes("Vaidya"));
    assert.equal((await t.page(path + "/paid", "POST")).status, 200);
    assert.match((await t.page(path)).text, /You've said it's paid/);
    const tab = await a.call("GET", "/tab");
    assert.equal(tab.people[0].claimed, true); assert.equal(tab.people[0].totals[0].amount, 40);
    assert.equal((await t.page("/t/aaaaaaaaaaaaaaaa")).status, 404);

    // He joins through the visit's own link: the claim and the free tab are his.
    await a.call("POST", "/tab/free", { with: "n:arjun <b>" });
    await t.prisma.outingGuest.create({ data: { token: `t-${z.id}`.slice(0, 40), outingId: o.id, name: "Arjun <b>", invitedById: a.id, claimedById: z.id } });
    await t.prisma.outingMember.create({ data: { outingId: o.id, userId: z.id, status: "joined", invitedById: a.id } });
    const after = await a.call("GET", "/tab");
    assert.deepEqual(after.people.map((x: Json) => [x.key, x.claimed]), [[`u:${z.id}`, true]]); assert.equal(after.free, `u:${z.id}`);
    await a.call("PUT", `/outings/${o.id}/paid`, { who: `u:${z.id}`, paid: true });
    assert.deepEqual((await a.call("GET", "/tab")).people[0].totals, []);
    assert.match((await t.page(path)).text, /all square/);
    // Taken off again, whichever name it went on under.
    await a.call("PUT", `/outings/${o.id}/paid`, { who: `u:${z.id}`, paid: false });
    assert.equal((await a.call("GET", "/tab")).people[0].totals[0].amount, 40);
    assert.equal((await a.call("GET", "/tab")).people[0].claimed, false);
  } finally { await t.done(); }
});

test("a trip's bills come down to the fewest payments, and settle together", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Priya Shah");
    await t.befriend(a, b);
    const ids: string[] = [];
    for (const [i, payer] of ["a", "b", "a"].entries()) {
      await a.log(`d${i}`, { place: { ...cafe, key: `J${i}`, applePlaceId: `J${i}`, name: `Place ${i}` } });
      const o = (await a.tag(`d${i}`, { friendIds: [b.id], guests: ["Mei"], takenOff: [], bill: even(90, { userId: a.id }, { userId: b.id }, { name: "Mei" }) })).outing;
      ids.push(o.id);
      await a.call("PUT", `/outings/${o.id}/payer`, { who: `u:${payer === "a" ? a.id : b.id}` });
    }
    const r = await a.call("POST", "/tab/trip", { outingIds: ids });
    assert.equal(r.bills, 3); assert.equal(r.payments.length, 1);
    assert.deepEqual([r.payments[0].from.name, r.payments[0].to.name, r.payments[0].amount], ["Mei", "Aditya Vaidya", 90]);
    const s = await a.call("POST", "/tab/trip", { outingIds: ids, settle: true });
    assert.deepEqual((await a.call("GET", "/tab")).people.flatMap((p: Json) => p.totals), []);
    await a.call("POST", "/tab/undo", { batch: s.batch });
    assert.equal((await a.call("POST", "/tab/trip", { outingIds: ids })).payments.length, 1);
    const stranger = await t.join("Sam Lee");
    assert.equal((await stranger.call("POST", "/tab/trip", { outingIds: ids })).bills, 0);
  } finally { await t.done(); }
});
