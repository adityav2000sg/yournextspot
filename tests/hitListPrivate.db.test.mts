import assert from "node:assert/strict";
import test from "node:test";

// Your hit list is yours: it counts for you, never for a friend. The lists people made themselves count for both.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;
const spot = (n: string) => ({ placeKey: n, place: { key: n, name: `Place ${n}`, experience: "restaurant", cuisine: "Thai", city: "Dubai", country: "AE", lat: 25.2 + n.length / 100, lng: 55.25, applePlaceId: n } });

test("a friend's hit list counts for nobody else", { skip }, async () => {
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
    return { id: user.id, call, list: (key: string, ...items: string[]) => call("PUT", `/lists/${key}`, { name: key, items: items.map(spot) }) };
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

    // A list Ben made: Ann's hit list meets it, and Ben is told nothing of Ann's.
    await b.list("date-night", "one");
    assert.deepEqual([await wants(a), await wants(b)], [["Place one"], []]);
    assert.deepEqual((await together(a, b)).find((p) => p.place.name === "Place one")!.wants.sort(), [b.id, "me"].sort());
    assert.deepEqual((await b.call("GET", "/lists")).lists.length, 2, "Nobody's own lists change");

    // Neither has a list at all: the same shape as ever, only empty.
    await a.call("PUT", "/lists/hit-list", { name: "Hit list", items: [] }); await b.list("date-night"); await b.list("hit-list");
    const none = await a.call("GET", "/friends/matches");
    assert.deepEqual([none.bothWant, none.bothBeen, await together(a, b)], [[], [], []]);
  } finally {
    server.closeAllConnections(); await new Promise((r) => server.close(r));
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } }); await prisma.$disconnect();
  }
});
