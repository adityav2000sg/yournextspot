import assert from "node:assert/strict";
import test from "node:test";

// Chats about places, the way two friends use them, over the real routes. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { chatsRouter } = await import("../server/src/routes/chats.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const { catchAsyncErrors } = await import("../server/src/lib/asyncErrors.ts");
  const app = express();
  app.use(express.json());
  app.use("/native", chatsRouter);
  app.use("/native", nativeRouter);
  catchAsyncErrors(app);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/native`;
  const tag = `chat-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const join = async (name: string, hasChats = true) => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, friendCode: `${name}${Math.random().toString(36).slice(2, 8)}`.toUpperCase() } });
    const token = signToken({ userId: user.id, email: user.email! });
    const raw = async (method: string, path: string, body?: unknown): Promise<{ status: number; body: Json }> => {
      const res = await fetch(base + path, {
        method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      const text = await res.text();
      return { status: res.status, body: text ? JSON.parse(text) : {} };
    };
    const call = async (method: string, path: string, body?: unknown) => {
      const r = await raw(method, path, body);
      assert.ok(r.status < 300, `${method} ${path}: ${r.status} ${JSON.stringify(r.body)}`);
      return r.body;
    };
    if (hasChats) await call("GET", "/chats");
    return { id: user.id, name, call, raw };
  };
  type Someone = Awaited<ReturnType<typeof join>>;
  const befriend = (a: Someone, b: Someone) => prisma.friendship.create({ data: { requesterId: a.id, addresseeId: b.id, status: "accepted" } });
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.chatRoom.deleteMany({ where: { seats: { some: { user: { email: { startsWith: tag } } } } } });
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
  };
  return { prisma, join, befriend, done };
}
let n = 0;
const id = () => `msg-${Date.now()}-${n++}`;
const nina = { placeKey: "apple-nina", place: { name: "Osteria Nina", city: "Singapore" } };
const soon = new Date(Date.now() + 9 * 86_400_000).toISOString().slice(0, 10);

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

test("a Reel sent to a friend turns into a night out", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben");
    await t.befriend(a, b);
    // It starts from a place, never from words.
    const early = await a.raw("POST", `/chats/with/${b.id}/messages`, { id: id(), text: "hi" });
    assert.deepEqual([early.status, early.body.code], [409, "place-first"]);
    assert.equal((await a.call("GET", `/chats/with/${b.id}`)).messages.length, 0);

    const sent = await a.call("POST", `/chats/with/${b.id}/places`, { id: id(), ...nina, link: "https://www.instagram.com/reel/abc/", text: "That pasta" });
    assert.deepEqual(sent.place.wants, [a.id]);
    const list = await b.call("GET", "/chats");
    assert.equal(list.chats[0].unread, 2);
    assert.equal(list.chats[0].last.text, "That pasta");
    assert.deepEqual(list.canChat, [a.id]);

    const yes = await b.call("PUT", `/chats/places/${sent.place.id}/want`, { want: true });
    assert.deepEqual(yes.place.wants, [a.id, b.id]);
    // A second tap says nothing new.
    await b.call("PUT", `/chats/places/${sent.place.id}/want`, { want: true });
    await b.call("PUT", `/chats/places/${sent.place.id}/day`, { day: soon, time: "20:00" });
    await a.call("PUT", `/chats/places/${sent.place.id}/day`, { day: soon, time: "19:30" });
    const room = await a.call("GET", `/chats/with/${b.id}`);
    assert.deepEqual(room.messages.map((m: Json) => [m.kind, m.mine]), [["place", true], ["text", true], ["want", false], ["day", true]]);
    assert.deepEqual([room.places[0].day, room.places[0].time], [soon, "19:30"]);
    assert.deepEqual(await a.call("GET", `/chats/with/${b.id}?rev=${room.rev}`), { same: true, rev: room.rev });
    await b.call("POST", `/chats/with/${a.id}/read`);
    assert.equal((await b.call("GET", "/chats")).chats[0].unread, 0);
    // The same place again is the same card.
    assert.equal((await b.call("POST", `/chats/with/${a.id}/places`, { id: id(), ...nina })).place.id, sent.place.id);
    for (const bad of [{ day: "2027-02-30" }, { day: soon, time: "25:00" }, {}]) assert.equal((await b.raw("PUT", `/chats/places/${sent.place.id}/day`, bad)).status, 400);
  } finally { await t.done(); }
});

test("sent twice on bad signal, or started by both at once: once in the chat", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben");
    await t.befriend(a, b);
    await Promise.all([a.call("POST", `/chats/with/${b.id}/places`, { id: id(), ...nina }), b.call("POST", `/chats/with/${a.id}/places`, { id: id(), ...nina })]);
    const m = { id: id(), text: "Friday?" };
    await a.call("POST", `/chats/with/${b.id}/messages`, m);
    await a.call("POST", `/chats/with/${b.id}/messages`, m);
    const together = { id: id(), text: "or Saturday" };
    await Promise.all([1, 2].map(() => a.raw("POST", `/chats/with/${b.id}/messages`, together)));
    const again = { id: id(), ...nina };
    const twice = await Promise.all([1, 2].map(() => a.call("POST", `/chats/with/${b.id}/places`, again)));
    assert.equal(twice[0].message.id, twice[1].message.id);
    const room = await a.call("GET", `/chats/with/${b.id}`);
    assert.equal(room.messages.filter((x: Json) => x.kind === "place").length, 3);
    assert.deepEqual(room.messages.filter((x: Json) => x.kind === "text").map((x: Json) => x.text), ["Friday?", "or Saturday"]);
    assert.equal(room.places.length, 1);
    // Nobody writes over someone else's message by reusing its id.
    assert.equal((await b.raw("POST", `/chats/with/${a.id}/messages`, { ...m, text: "no" })).status, 400);
  } finally { await t.done(); }
});

test("only friends: strangers, a block and an ended friendship all close it for both", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cleo"), old = await t.join("Olu", false);
    await t.befriend(a, b); await t.befriend(a, old);
    assert.equal((await c.raw("POST", `/chats/with/${a.id}/places`, { id: id(), ...nina })).status, 404);
    assert.equal((await a.raw("POST", `/chats/with/${old.id}/places`, { id: id(), ...nina })).body.code, "old-app");
    const { place, message } = await a.call("POST", `/chats/with/${b.id}/places`, { id: id(), ...nina });
    assert.equal((await c.raw("PUT", `/chats/places/${place.id}/want`, { want: true })).status, 404);
    assert.equal((await c.raw("DELETE", `/chats/messages/${message.id}`)).status, 403);
    assert.equal((await c.raw("POST", "/reports", { messageId: message.id, reason: "spam" })).status, 404);
    await b.call("POST", `/blocks/${a.id}`);
    for (const [x, y] of [[a, b], [b, a]] as const) {
      assert.equal((await x.raw("GET", `/chats/with/${y.id}`)).status, 404);
      assert.equal((await x.raw("POST", `/chats/with/${y.id}/messages`, { id: id(), text: "hello" })).status, 404);
      assert.equal((await x.raw("PUT", `/chats/places/${place.id}/day`, { day: soon })).status, 404);
      assert.equal((await x.call("GET", "/chats")).chats.length, 0);
    }
    // Reporting still works after the block.
    await b.call("POST", "/reports", { messageId: message.id, reason: "harassment" });
  } finally { await t.done(); }
});

test("the filter, a report that outlives unsend, a ban, and deleting an account", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben");
    await t.befriend(a, b);
    await a.call("POST", `/chats/with/${b.id}/places`, { id: id(), ...nina });
    assert.equal((await a.raw("POST", `/chats/with/${b.id}/messages`, { id: id(), text: "kill yourself" })).status, 400);
    const rude = await a.call("POST", `/chats/with/${b.id}/messages`, { id: id(), text: "you eat like a pig" });
    await b.call("POST", "/reports", { messageId: rude.message.id, reason: "harassment" });
    assert.equal((await b.raw("DELETE", `/chats/messages/${rude.message.id}`)).status, 403);
    await a.call("DELETE", `/chats/messages/${rude.message.id}`);
    assert.equal((await b.call("GET", `/chats/with/${a.id}`)).messages.length, 1);
    const report = await t.prisma.contentReport.findFirstOrThrow({ where: { messageId: rude.message.id } });
    assert.deepEqual([report.commentText, report.reportedUserId], ["you eat like a pig", a.id]);
    await t.prisma.user.update({ where: { id: a.id }, data: { bannedAt: new Date() } });
    assert.ok((await a.raw("POST", `/chats/with/${b.id}/messages`, { id: id(), text: "sorry" })).status >= 400);
    await t.prisma.user.update({ where: { id: a.id }, data: { bannedAt: null } });
    const { deleteAccount } = await import("../server/src/lib/account.ts");
    await deleteAccount(a.id);
    assert.equal(await t.prisma.chatSeat.count({ where: { userId: b.id } }), 0);
    assert.equal(await t.prisma.chatRoom.count({ where: { pairKey: { contains: b.id } } }), 0);
    assert.equal((await t.prisma.contentReport.findFirstOrThrow({ where: { id: report.id } })).commentText, "you eat like a pig");
  } finally { await t.done(); }
});

test("taking back the only thing sent leaves nothing behind, and old messages page back in order", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben");
    await t.befriend(a, b);
    const first = await a.call("POST", `/chats/with/${b.id}/places`, { id: id(), ...nina });
    await a.call("DELETE", `/chats/messages/${first.message.id}`);
    assert.equal((await b.call("GET", "/chats")).chats.length, 0);
    assert.equal(await t.prisma.chatPlace.count({ where: { id: first.place.id } }), 0);
    await a.call("POST", `/chats/with/${b.id}/places`, { id: id(), ...nina });
    const room = await t.prisma.chatRoom.findFirstOrThrow({ where: { seats: { some: { userId: a.id } } } });
    // Sixty at the very same moment: the page still ends and starts cleanly.
    const at = new Date();
    await t.prisma.chatMessage.createMany({ data: Array.from({ length: 60 }, (_, i) => ({ id: `${room.id}-${String(i).padStart(3, "0")}`, roomId: room.id, userId: b.id, kind: "text", text: `${i}`, createdAt: at })) });
    const newest = await a.call("GET", `/chats/with/${b.id}`);
    const older = await a.call("GET", `/chats/with/${b.id}?before=${newest.messages[0].id}`);
    assert.deepEqual([newest.messages.length, newest.more, older.messages.length, older.more], [50, true, 11, false]);
    assert.equal(new Set([...newest.messages, ...older.messages].map((m: Json) => m.id)).size, 61);
  } finally { await t.done(); }
});

test("the day is said in the reader's language and never moves with the clock", async () => {
  const { dayWords, isDay } = await import("../server/src/lib/chats.ts");
  assert.equal(dayWords("2027-01-08", "20:00", "en"), "Friday 8 January, 20:00");
  assert.match(dayWords("2027-01-08", null, "pl"), /stycznia/);
  assert.equal(isDay("2027-02-30"), false);
});
