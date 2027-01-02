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

    // She says she's sent the last 10: what he'd agreed already stays agreed, and taking it back leaves it so.
    await a.call("PUT", `/outings/${two.id}/payer`, { who: null });
    const more = await b.call("POST", "/tab/settle", { with: `u:${a.id}` });
    const left = async (who = a) => (await who.call("GET", "/tab")).people[0].totals.map((x: Json) => x.amount);
    assert.deepEqual(await left(), [10]);
    await b.call("POST", "/tab/undo", { batch: more.batch });
    assert.deepEqual(await left(), [10]);

    // Ticked off at 60, then the bill goes down to 80: her part is 40, and he owes her 20 back.
    await a.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: true });
    assert.deepEqual(await left(), []);
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(80, { userId: a.id }, { userId: b.id }) });
    assert.deepEqual(await left(), [-20]); assert.deepEqual(await left(b), [20]);
    const row = (await a.call("GET", "/tab")).people[0].bills;
    assert.deepEqual(row.map((x: Json) => [x.amount, x.left, x.youPaid, x.settled, x.back]), [[-20, -20, true, false, true]]);
    assert.deepEqual((await a.call("GET", `/outings/${one.id}`)).outing.paid, [`u:${b.id}`], "Her share is paid all the same");
    // He can only say he's sent it back; she says it arrived.
    assert.equal((await a.call("POST", "/tab/settle", { with: `u:${b.id}` })).claimed, true);
    assert.deepEqual(await left(), [-20]);
    const back = await b.call("POST", "/tab/settle", { with: `u:${a.id}` });
    assert.equal(back.claimed, false); assert.deepEqual(await left(), []); assert.ok((await a.call("GET", "/tab")).people[0].settledAt);
    // Up again to 100: her part is 50, she has paid 40 in all.
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(100, { userId: a.id }, { userId: b.id }) });
    assert.deepEqual(await left(), [10]);
    await a.call("POST", "/tab/settle", { with: `u:${b.id}` }); assert.deepEqual(await left(), []);
    // His tick taken off her share: nothing was paid, either way.
    await a.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: false });
    assert.deepEqual(await left(), [50]);

    // Ticked off with the wrong one down as paying, then put right: he owes his half, not his half and hers.
    await a.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: true });
    await a.call("PUT", `/outings/${one.id}/payer`, { who: `u:${b.id}` });
    assert.deepEqual(await left(), [-50]);
    await b.call("POST", "/tab/settle", { with: `u:${a.id}` }); assert.deepEqual(await left(), []);
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(120, { userId: a.id }, { userId: b.id }) });
    assert.deepEqual(await left(), [-10], "Only what it went up by");
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(80, { userId: a.id }, { userId: b.id }) });
    assert.deepEqual(await left(), [10], "He paid 50 for a part of 40");

    // Back part of the way, up again, a claim on top and taken back: nothing agreed is lost or counted twice.
    await a.call("POST", "/tab/settle", { with: `u:${b.id}` }); assert.deepEqual(await left(), []);
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(100, { userId: a.id }, { userId: b.id }) });
    assert.deepEqual(await left(), [-10]);
    const again = await a.call("POST", "/tab/settle", { with: `u:${b.id}` }); assert.deepEqual(await left(), [-10]);
    await a.call("POST", "/tab/undo", { batch: again.batch }); assert.deepEqual(await left(), [-10]);
    await b.call("POST", "/tab/settle", { with: `u:${a.id}` }); assert.deepEqual(await left(), []);

    // The first tab opened stays the free one.
    assert.equal((await a.call("POST", "/tab/free", { with: `u:${b.id}` })).free, `u:${b.id}`);
    assert.equal((await a.call("POST", "/tab/free", { with: `u:${c.id}` })).free, `u:${b.id}`);
  } finally { await t.done(); }
});

test("a friend who paid and is taken off the split is owed it back", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Aditya Vaidya"), b = await t.join("Priya Shah"), c = await t.join("Ana Lopez"), d = await t.join("Sam Lee");
    for (const x of [b, c, d]) await t.befriend(a, x);
    const row = async (who: typeof a, other: string) => (await who.call("GET", "/tab")).people.find((p: Json) => p.key === other);
    const short = (p: Json | undefined) => p && [p.name, p.totals.map((x: Json) => x.amount), p.bills.map((x: Json) => [x.place, x.amount, x.left, x.settled, x.back])];
    await a.log("one");
    const all = [{ userId: a.id }, { userId: b.id }, { userId: c.id }, { userId: d.id }];
    const one = (await a.tag("one", { friendIds: [b.id, c.id, d.id], takenOff: [], bill: even(200, ...all) })).outing;
    await a.call("PUT", `/outings/${one.id}/payer`, { who: `u:${a.id}` });
    await b.log("one-b", { outingId: one.id });
    await c.call("POST", `/outings/${one.id}/accept`);
    await a.call("PUT", `/outings/${one.id}/paid`, { who: `u:${b.id}`, paid: true });
    await a.call("PUT", `/outings/${one.id}/paid`, { who: `u:${c.id}`, paid: true });

    // Priya's only off the split; Ana's off the visit; Sam never paid.
    await a.tag("one", { friendIds: [b.id], takenOff: [c.id, d.id], bill: even(200, { userId: a.id }) });
    assert.deepEqual(short(await row(a, `u:${b.id}`)), ["Priya Shah", [-50], [["Orto", -50, -50, false, true]]]);
    assert.deepEqual(short(await row(b, `u:${a.id}`)), ["Aditya Vaidya", [50], [["Orto", 50, 50, false, true]]]);
    assert.deepEqual(short(await row(a, `u:${c.id}`)), ["Ana Lopez", [-50], [["Orto", -50, -50, false, true]]]);
    assert.equal(await row(a, `u:${d.id}`), undefined, "Sam never paid");
    assert.deepEqual((await c.call("GET", "/tab")).people, [], "Ana can't open that visit any more");
    await c.call("GET", `/outings/${one.id}`, undefined, 404);
    assert.deepEqual((await a.call("GET", `/outings/${one.id}`)).outing.paid, []);

    // The page sent to Ana says how much, not where or when.
    const page = await t.page(new URL((await a.call("POST", "/tab/link", { with: `u:${c.id}` })).url).pathname);
    assert.match(page.text, /50\.00/); assert.doesNotMatch(page.text, /Orto|December/);

    // Priya can say it arrived, so he only claims. Ana can't, so his word does; and Undo brings it back.
    assert.equal((await a.call("POST", "/tab/settle", { with: `u:${b.id}` })).claimed, true);
    assert.equal((await b.call("POST", "/tab/settle", { with: `u:${a.id}` })).claimed, false);
    assert.deepEqual(short(await row(a, `u:${b.id}`)), ["Priya Shah", [], [["Orto", -50, 0, true, true]]]);
    const sent = await a.call("POST", "/tab/settle", { with: `u:${c.id}` });
    assert.equal(sent.claimed, false); assert.deepEqual((await row(a, `u:${c.id}`)).totals, []);
    await a.call("POST", "/tab/undo", { batch: sent.batch });
    assert.equal((await row(a, `u:${c.id}`)).totals[0].amount, -50);
    // Ana deletes her account: nobody to owe.
    await t.prisma.user.delete({ where: { id: c.id } });
    assert.equal(await row(a, `u:${c.id}`), undefined);

    // Back on the split after getting it back: the share's owed again.
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(200, { userId: a.id }, { userId: b.id }) });
    assert.equal((await row(a, `u:${b.id}`)).totals[0].amount, 100);

    // "Sam" typed in and ticked, then Sam tagged in his place: paid, and nothing to give back. Unticked, he owes it.
    await a.log("two", { place: { ...cafe, key: "I2", applePlaceId: "I2", name: "Atlas" } });
    const two = (await a.tag("two", { friendIds: [], guests: ["Sam"], namesOff: [], takenOff: [], bill: even(60, { userId: a.id }, { name: "Sam" }) })).outing;
    await a.call("PUT", `/outings/${two.id}/payer`, { who: `u:${a.id}` });
    await a.call("PUT", `/outings/${two.id}/paid`, { who: "n:sam", paid: true });
    await a.tag("two", { friendIds: [], guests: ["Sam Lee"], namesOff: ["Sam"], takenOff: [], bill: even(60, { userId: a.id }, { name: "Sam Lee" }) });
    assert.equal(await row(a, "n:sam"), undefined); assert.deepEqual((await row(a, "n:sam lee")).totals, [], "The name written out is the same person");
    await a.tag("two", { friendIds: [d.id], guests: [], namesOff: ["Sam Lee"], takenOff: [], bill: even(60, { userId: a.id }, { userId: d.id }) });
    assert.equal(await row(a, "n:sam"), undefined);
    assert.deepEqual((await row(a, `u:${d.id}`)).totals, []);
    await a.call("PUT", `/outings/${two.id}/paid`, { who: `u:${d.id}`, paid: false });
    assert.equal((await row(a, `u:${d.id}`)).totals[0].amount, 30);
  } finally { await t.done(); }
});

test("they say they've paid: not yet, or I got it, for what they said and no more", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Lim"), b = await t.join("Ben Ong"); await t.befriend(a, b);
    const bill = async (n: string, total: number, payer = a) => {
      await a.log(n, { place: { ...cafe, key: n, applePlaceId: n, name: n } });
      const o = (await a.tag(n, { friendIds: [b.id], takenOff: [], bill: even(total, { userId: a.id }, { userId: b.id }) })).outing;
      await b.log(`${n}-b`, { outingId: o.id, place: { ...cafe, key: n, applePlaceId: n, name: n } });
      await a.call("PUT", `/outings/${o.id}/payer`, { who: `u:${payer.id}` });
      return o.id as string;
    };
    const one = await bill("one", 100), two = await bill("two", 30, b);
    const A = `u:${a.id}`, B = `u:${b.id}`;
    const her = async () => { const p = (await a.call("GET", "/tab")).people[0]; return [p.totals.map((x: Json) => x.amount), p.claimed, p.bills.filter((x: Json) => x.claimed).length]; };

    // Nothing said yet, so there's nothing to answer. Nor can whoever said it answer for her.
    assert.equal((await a.call("POST", "/tab/not-yet", { with: B })).back, 0);
    await b.call("POST", "/tab/settle", { with: A }); assert.deepEqual(await her(), [[35], true, 2]);
    assert.equal((await b.call("POST", "/tab/not-yet", { with: A })).back, 0); assert.deepEqual(await her(), [[35], true, 2]);
    assert.equal((await a.call("POST", "/tab/not-yet", { with: B })).back, 2); assert.deepEqual(await her(), [[35], false, 0]);
    assert.equal((await b.call("GET", "/tab")).people[0].claimed, false, "He can say it again");

    // One bill only.
    await b.call("PUT", `/outings/${one}/paid`, { who: B, paid: true }); assert.deepEqual(await her(), [[35], true, 1]);
    assert.equal((await a.call("POST", "/tab/not-yet", { with: B, outingId: two })).back, 0);
    assert.equal((await a.call("POST", "/tab/not-yet", { with: B, outingId: one })).back, 1); assert.deepEqual(await her(), [[35], false, 0]);

    // Another dinner after he said it: "I got it" is about what he said, and the new one is still owed.
    await b.call("POST", "/tab/settle", { with: A }); await bill("three", 50);
    assert.deepEqual(await her(), [[60], true, 2]);
    const got = await a.call("POST", "/tab/settle", { with: B, said: true });
    assert.equal(got.claimed, false); assert.deepEqual(await her(), [[25], false, 0]);
    // Agreed is agreed: "not yet" doesn't reach it.
    assert.equal((await a.call("POST", "/tab/not-yet", { with: B })).back, 0); assert.deepEqual(await her(), [[25], false, 0]);

    // The first bill goes up after she agreed: taking back what he says of the rest leaves what she'd agreed.
    await a.tag("one", { friendIds: [b.id], takenOff: [], bill: even(120, { userId: a.id }, { userId: b.id }) });
    await b.call("POST", "/tab/settle", { with: A }); assert.deepEqual(await her(), [[35], true, 2]);
    assert.equal((await a.call("POST", "/tab/not-yet", { with: B })).back, 2); assert.deepEqual(await her(), [[35], false, 0]);
  } finally { await t.done(); }
});

test("a bill outlives the visit it came from, until it's settled", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Lena"), b = await t.join("Nils"), c = await t.join("Vera"), d = await t.join("Oscar");
    for (const x of [b, c, d]) await t.befriend(a, x);
    await a.log("1");
    await a.tag("1", { friendIds: [b.id, c.id, d.id], guests: [], takenOff: [], namesOff: [] });
    const id = (await b.waiting()).invites[0].id as string;
    for (const x of [b, c, d]) await x.log("1" + x.id, { outingId: id });
    // Oscar is at the table and has no part in the bill.
    await a.tag("1", { friendIds: [b.id, c.id, d.id], guests: [], takenOff: [], namesOff: [], bill: even(90, { userId: a.id }, { userId: b.id }, { userId: c.id }) });
    await a.call("PUT", `/outings/${id}/payer`, { who: `u:${a.id}` });
    const owes = async (x: typeof a, y: typeof a) => ((await x.call("GET", "/tab")).people as Json[]).find((p) => p.userId === y.id)?.totals[0]?.amount;
    const there = async () => (await t.prisma.outing.count({ where: { id } })) === 1;

    await a.call("DELETE", `/visits/${a.key("1")}`, undefined, 204);
    assert.equal(await owes(a, b), 30, "whoever paid still has it");
    assert.equal(await owes(b, a), -30);
    await a.call("GET", `/outings/${id}`, undefined, 404);
    await a.call("PUT", `/outings/${id}/payer`, { who: `u:${b.id}` }, 404);

    // Deleted with no money in it: nothing of it is left to see or tick.
    await d.call("DELETE", `/visits/${d.key("1" + d.id)}`, undefined, 204);
    assert.deepEqual((await d.call("GET", "/tab")).people, []);
    assert.equal((await d.call("POST", "/tab/trip", { outingIds: [id], settle: true })).bills, 0);
    await d.call("PUT", `/outings/${id}/paid`, { who: `u:${b.id}`, paid: true }, 404);
    assert.equal(await owes(a, b), 30);

    // Whoever owes can't make it go by deleting last.
    await b.call("DELETE", `/visits/${b.key("1" + b.id)}`, undefined, 204);
    await c.call("DELETE", `/visits/${c.key("1" + c.id)}`, undefined, 204);
    assert.equal(await owes(a, b), 30, "everyone's deleted theirs");
    assert.equal(await owes(c, a), -30);
    await b.call("PUT", `/outings/${id}/paid`, { who: `u:${b.id}`, paid: true });
    await a.call("PUT", `/outings/${id}/paid`, { who: `u:${b.id}`, paid: true });
    const { batch } = await a.call("POST", "/tab/settle", { with: `u:${c.id}` });
    assert.deepEqual((await a.call("GET", "/tab")).people, [], "settled: gone");
    await a.call("POST", "/tab/undo", { batch });
    assert.equal(await owes(a, c), 30, "and back with Undo");
    await a.call("POST", "/tab/settle", { with: `u:${c.id}` });
    assert.ok(await there());
    await t.prisma.tabMark.updateMany({ where: { outingId: id }, data: { createdAt: new Date(Date.now() - 2 * 86_400_000) } });
    await a.call("GET", "/tab");
    for (let i = 0; i < 20 && (await there()); i++) await new Promise((r) => setTimeout(r, 50));
    assert.ok(!(await there()), "a day after it's settled nothing of the visit is kept");
  } finally { await t.done(); }
});

test("deleting a visit nobody else had said yes to takes its bill with it", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Lena"), b = await t.join("Nils");
    await t.befriend(a, b);
    await a.log("1");
    await a.tag("1", { friendIds: [b.id], guests: [], takenOff: [], namesOff: [], bill: even(90, { userId: a.id }, { userId: b.id }) });
    const id = (await b.waiting()).invites[0].id as string;
    await a.call("PUT", `/outings/${id}/payer`, { who: `u:${a.id}` });
    await a.call("DELETE", `/visits/${a.key("1")}`, undefined, 204);
    assert.equal((await b.waiting()).invites.length, 0);
    assert.equal(await t.prisma.outing.count({ where: { id } }), 0);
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
