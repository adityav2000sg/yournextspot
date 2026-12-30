import assert from "node:assert/strict";
import test from "node:test";

// Whose turn it is to pick in a crew, the way a table uses it, over the real routes. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;

type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { crewsRouter } = await import("../server/src/routes/crews.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/native", crewsRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/native`;
  const tag = `crew-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const join = async (name: string) => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, friendCode: `${name}${Math.random().toString(36).slice(2, 8)}`.toUpperCase() } });
    const token = signToken({ userId: user.id, email: user.email! });
    const call = async (method: string, path: string, body?: unknown): Promise<Json> => {
      const res = await fetch(base + path, {
        method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      const text = await res.text();
      assert.ok(res.ok, `${method} ${path}: ${res.status} ${text}`);
      return text ? JSON.parse(text) : {};
    };
    return { id: user.id, name, call };
  };
  type Someone = Awaited<ReturnType<typeof join>>;
  const befriend = (a: Someone, b: Someone) => prisma.friendship.create({ data: { requesterId: a.id, addresseeId: b.id, status: "accepted" } });
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.crew.deleteMany({ where: { members: { some: { user: { email: { startsWith: tag } } } } } });
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
  };
  /** Three friends in a crew, in the order they're given. */
  const crew = async (a: Someone, ...others: Someone[]) => {
    for (const o of others) await befriend(a, o);
    return (await a.call("POST", "/crews", { name: "Table four", memberIds: others.map((o) => o.id) })).id as string;
  };
  const turn = async (p: Someone, id: string) => (await p.call("GET", `/crews/${id}`)).nextPicker.name as string;
  return { prisma, join, befriend, done, crew, turn };
}

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

for (const old of [true, false]) test(`two people tap Picked for the same pick: nobody is skipped (${old ? "1.3.5" : "1.3.6"})`, { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cleo");
    const id = await t.crew(a, b, c), body = (was: { id: string }) => (old ? {} : { was: was.id });
    assert.equal(await t.turn(a, id), "Ana");
    // At the very same moment.
    const both = await Promise.all([a.call("POST", `/crews/${id}/picked`, body(a)), b.call("POST", `/crews/${id}/picked`, body(a))]);
    assert.deepEqual(both.map((r) => r.nextPicker.name), ["Ben", "Ben"]);
    // And one a moment later, from a page that was still open.
    assert.equal((await c.call("POST", `/crews/${id}/picked`, body(a))).nextPicker.name, "Ben");
    assert.equal(await t.turn(c, id), "Ben");
    if (old) return;
    // The next pick, straight after, is a real one.
    assert.equal((await b.call("POST", `/crews/${id}/picked`, body(b))).nextPicker.name, "Cleo");
    assert.equal((await b.call("POST", `/crews/${id}/picked`, body(c))).nextPicker.name, "Ana");
  } finally { await t.done(); }
});

test("one person moving the turn on several times still can, on 1.3.5 too", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cleo");
    const id = await t.crew(a, b, c), names: string[] = [];
    for (let i = 0; i < 4; i++) names.push((await a.call("POST", `/crews/${id}/picked`, {})).nextPicker.name);
    assert.deepEqual(names, ["Ben", "Cleo", "Ana", "Ben"]);
  } finally { await t.done(); }
});

test("the turn stays put when somebody joins or leaves, and goes to the next one when it's them who left", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cleo"), d = await t.join("Dan"), e = await t.join("Eve");
    const id = await t.crew(a, b, c);
    // Once round and on to Ben, so the count is past the number of people.
    for (let i = 0; i < 4; i++) await a.call("POST", `/crews/${id}/picked`, {});
    assert.equal(await t.turn(a, id), "Ben");
    await t.befriend(a, d);
    await a.call("PUT", `/crews/${id}`, { addIds: [d.id] });
    assert.equal(await t.turn(a, id), "Ben", "added by a friend");
    await a.call("POST", `/crews/${id}/link`, {});
    const { token } = await t.prisma.crewLink.findFirstOrThrow({ where: { crewId: id } });
    assert.equal((await e.call("POST", `/crew-links/${token}/join`, {})).joined, true);
    assert.equal(await t.turn(a, id), "Ben", "joined by the link");
    await a.call("POST", `/crews/${id}/leave`, {});
    assert.equal(await t.turn(b, id), "Ben", "somebody before them left");
    await d.call("POST", `/crews/${id}/leave`, {});
    assert.equal(await t.turn(b, id), "Ben", "somebody after them left");
    await b.call("POST", `/crews/${id}/leave`, {});
    assert.equal(await t.turn(c, id), "Cleo", "it was theirs");
    assert.equal((await c.call("POST", `/crews/${id}/picked`, { was: c.id })).nextPicker.name, "Eve");
    // The last in line leaves on their turn: back to the first.
    await e.call("POST", `/crews/${id}/leave`, {});
    assert.equal(await t.turn(c, id), "Cleo");
    await c.call("POST", `/crews/${id}/leave`, {});
  } finally { await t.done(); }
});
