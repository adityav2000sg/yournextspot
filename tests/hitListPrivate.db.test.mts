import assert from "node:assert/strict";
import test from "node:test";

// What a friend may know of your lists: the ones you shared with a link or put them on. Never your hit list, never one you kept to yourself.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;
const spot = (n: string) => ({ placeKey: n, place: { key: n, name: `Place ${n}`, experience: "restaurant", cuisine: "Thai", city: "Dubai", country: "AE", lat: 25.2 + n.length / 100, lng: 55.25, applePlaceId: n } });

test("a friend's list counts only when it's shared or you're on it", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { friendMatchesRouter } = await import("../server/src/routes/friendMatches.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express(); app.use(express.json()); app.use("/native", nativeRouter); app.use("/native", friendMatchesRouter);
  const server = app.listen(0); await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/native`, tag = `hit-${Date.now()}`;
  const join = async (name: string) => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, shareVisits: true } });
    const token = signToken({ userId: user.id, email: user.email });
    const call = async (method: string, path: string, body?: unknown): Promise<Json> => {
      const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
      assert.ok(r.ok, `${method} ${path}: ${r.status}`); return r.json();
    };
    return { id: user.id, call, list: (key: string, ...items: string[]) => call("PUT", `/lists/${key}`, { name: key, items: items.map(spot) }),
      open: (key: string, how: Json, ...items: string[]) => call("PUT", `/lists/${key}`, { name: key, items: items.map(spot), ...how }) };
  };
  try {
    const a = await join("Ann"), b = await join("Ben");
    await prisma.friendship.create({ data: { requesterId: a.id, addresseeId: b.id, status: "accepted" } });
    const wants = async (p: typeof a) => (await p.call("GET", "/friends/matches")).bothWant.map((w: Json) => w.place.name);
    const together = async (p: typeof a, o: typeof a) => (await p.call("POST", "/friends/together", { friendIds: [o.id] })).picks as Json[];

    await a.list("hit-list", "one"); await b.list("hit-list", "one", "three33");
    assert.deepEqual([await wants(a), await wants(b)], [[], []]);
    // Yours still counts for you, and says nothing about them.
    const mine = await together(a, b);
    assert.deepEqual(mine.map((p) => [p.place.name, p.wants]), [["Place one", ["me"]]]);
    assert.ok(!mine[0].why.includes("Ben"), mine[0].why);

    // A list Ben made and showed nobody says nothing to Ann.
    await b.list("date-night", "one");
    assert.deepEqual([await wants(a), await wants(b)], [[], []]);
    assert.deepEqual((await together(a, b)).find((p) => p.place.name === "Place one")!.wants, ["me"]);

    // Shared with a link, or with Ann on it: Ann's hit list meets it, and Ben is still told nothing of Ann's.
    const c = await join("Cat");
    await prisma.friendship.create({ data: { requesterId: c.id, addresseeId: b.id, status: "accepted" } });
    await c.list("hit-list", "one");
    await b.open("date-night", { shared: false, collaboratorIds: [a.id] }, "one");
    assert.deepEqual([await wants(a), await wants(b), await wants(c)], [["Place one"], [], []], "Only the friend who's on it");
    await b.open("date-night", { shared: false, collaboratorIds: [] }, "one");
    assert.deepEqual([await wants(a), await wants(c)], [[], []], "Taken off it again");
    await b.open("date-night", { shared: true }, "one");
    assert.deepEqual(await wants(c), ["Place one"], "The link is on");
    assert.deepEqual([await wants(a), await wants(b)], [["Place one"], []]);
    assert.deepEqual((await together(a, b)).find((p) => p.place.name === "Place one")!.wants.sort(), [b.id, "me"].sort());
    assert.deepEqual((await b.call("GET", "/lists")).lists.length, 2, "Nobody's own lists change");

    // "Tell friends when you both want to try a place?" Both have to say yes. Then every list counts, but only for a place both saved.
    await b.open("date-night", { shared: false }, "two22"); await a.list("hit-list", "one", "two22");
    const me = async (p: typeof a, tellMatches: boolean) => (await p.call("PATCH", "/me", { tellMatches })).user.tellMatches;
    assert.deepEqual([(await b.call("GET", "/me")).user.tellMatches, await wants(a)], [null, []], "Not asked");
    assert.deepEqual([await me(b, false), await wants(a)], [false, []], "No");
    assert.equal(await me(b, true), true);
    const why = async () => (await together(a, b)).find((p) => p.place.name === "Place one")!.wants.sort();
    assert.deepEqual([await wants(a), await wants(b), await why()], [[], [], ["me"]], "Ben's yes and no answer from Ann: neither hears");
    await me(a, false);
    assert.deepEqual([await wants(a), await wants(b), await why()], [[], [], ["me"]], "Ben's yes and Ann's no: neither hears");
    await me(a, true);
    assert.deepEqual([(await wants(a)).sort(), (await wants(b)).sort()], [["Place one", "Place two22"], ["Place one", "Place two22"]], "Both said yes: both hear");
    assert.deepEqual(await wants(c), [], "Cat never answered");
    const asked = await together(a, b);
    assert.deepEqual(asked.find((p) => p.place.name === "Place one")!.wants.sort(), [b.id, "me"].sort());
    assert.ok(!asked.some((p) => p.place.name === "Place three33"), "Only Ben saved it, so it stays his");
    assert.deepEqual([await me(b, false), await wants(a)], [false, []], "Taken back");
    assert.deepEqual(await wants(b), [], "And Ben hears nothing of hers either");

    // Neither has a list at all: the same shape as ever, only empty.
    await a.call("PUT", "/lists/hit-list", { name: "Hit list", items: [] }); await b.list("date-night"); await b.list("hit-list");
    const none = await a.call("GET", "/friends/matches");
    assert.deepEqual([none.bothWant, none.bothBeen, await together(a, b)], [[], [], []]);
  } finally {
    server.closeAllConnections(); await new Promise((r) => server.close(r));
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } }); await prisma.$disconnect();
  }
});
