import assert from "node:assert/strict";
import test from "node:test";

// A crew's chat, the way a table of friends uses it, and the way strangers, blocked people and people in the UK can't, over the real routes. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { chatsRouter } = await import("../server/src/routes/chats.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { crewsRouter } = await import("../server/src/routes/crews.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const { catchAsyncErrors } = await import("../server/src/lib/asyncErrors.ts");
  const app = express();
  app.use(express.json());
  app.use("/native", chatsRouter);
  app.use("/native", crewsRouter);
  app.use("/native", nativeRouter);
  catchAsyncErrors(app);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/native`;
  const tag = `cc-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const join = async (name: string, hasChats = true) => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, friendCode: `${name}${Math.random().toString(36).slice(2, 8)}`.toUpperCase() } });
    const token = signToken({ userId: user.id, email: user.email! });
    const raw = async (method: string, path: string, body?: unknown, more: Record<string, string> = {}): Promise<{ status: number; body: Json }> => {
      const res = await fetch(base + path, {
        method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json", "x-store-country": "SGP", "x-time-zone": "Asia/Singapore", ...more },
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
    await prisma.crew.deleteMany({ where: { members: { some: { user: { email: { startsWith: tag } } } } } });
    await prisma.chatRoom.deleteMany({ where: { seats: { some: { user: { email: { startsWith: tag } } } } } });
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
  };
  /** A crew the first one starts with their friends, everyone in its chat. */
  const crew = async (a: Someone, ...others: Someone[]) => {
    for (const o of others) await befriend(a, o);
    const id = (await a.call("POST", "/crews", { name: "Thursday lot", memberIds: others.map((o) => o.id) })).id as string;
    for (const p of [a, ...others]) await p.call("POST", `/chats/crews/${id}/join`);
    return { id, at: `/chats/with/crew:${id}` };
  };
  return { prisma, join, befriend, done, crew };
}
let n = 0;
const id = () => `msg-${Date.now()}-${n++}`;
const nina = { placeKey: "apple-nina", place: { name: "Osteria Nina", city: "Singapore" } };
const soon = new Date(Date.now() + 9 * 86_400_000).toISOString().slice(0, 10);

const red = { placeKey: "apple-red", place: { name: "Red Frog", city: "Lisbon" } };
const say = (p: { call: (m: string, path: string, body?: unknown) => Promise<Json> }, at: string, text: string, more = {}) => p.call("POST", `${at}/messages`, { id: id(), text, ...more });
const words = (r: Json) => r.messages.filter((m: Json) => m.kind === "text").map((m: Json) => m.text);
const trip = { title: "Lisbon in March", first: "2027-03-04", last: "2027-03-05", days: [{ day: "2027-03-04", stops: [{ placeKey: "p1", name: "Taberna", kind: "dinner", lat: 38.7, lng: -9.1, line: "Priya loved it" }] }] };

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

test("being in a crew isn't being in its chat: you come in, see it from then on, and can go", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cleo");
    await t.befriend(a, b); await t.befriend(a, c);
    const id = (await a.call("POST", "/crews", { name: "Thursday lot", memberIds: [b.id, c.id] })).id, at = `/chats/with/crew:${id}`;
    const before = await b.call("GET", at);
    assert.deepEqual([before.joined, before.people.filter((p: Json) => p.in).length, before.messages], [false, 0, []]);
    assert.equal((await b.raw("POST", `${at}/messages`, { id: "aaaaaaaa1", text: "Hi" })).status, 403);
    await a.call("POST", `/chats/crews/${id}/join`);
    await say(a, at, "Before you came");
    const peek = await b.call("GET", at);
    assert.deepEqual(peek.messages, []);
    assert.deepEqual(peek.people.filter((p: Json) => p.in).map((p: Json) => p.name), ["Ana"]);
    assert.equal((await b.raw("GET", `${at}/search?q=before`)).status, 403);
    await b.call("POST", `/chats/crews/${id}/join`);
    await b.call("POST", `/chats/crews/${id}/join`);
    await say(a, at, "Now you're here");
    assert.deepEqual(words(await b.call("GET", at)), ["Now you're here"]);
    assert.deepEqual((await b.call("GET", `${at}/search?q=before`)).messages, []);
    assert.deepEqual(words(await a.call("GET", at)), ["Before you came", "Now you're here"]);
    assert.equal((await a.call("GET", at)).messages.filter((m: Json) => m.kind === "in").length, 2);
    const row = (await b.call("GET", "/chats")).crews[0];
    assert.deepEqual([row.joined, row.unread, row.last.text, row.crew.name], [true, 1, "Now you're here", "Thursday lot"]);
    assert.equal((await b.call("GET", "/chats")).chats.length, 0);
    assert.equal((await c.call("GET", "/chats")).crews[0].last, null);
    await b.call("POST", `/chats/crews/${id}/leave`);
    assert.equal((await b.raw("POST", `${at}/messages`, { id: "aaaaaaaa2", text: "Hi" })).status, 403);
    assert.equal(await t.prisma.crewMember.count({ where: { crewId: id, userId: b.id } }), 1);
    await a.call("POST", `/chats/crews/${id}/leave`);
    assert.equal(await t.prisma.chatRoom.count({ where: { crewId: id } }), 0);
  } finally { await t.done(); }
});

test("a vote: one voice each, the winner becomes the plan with everyone who chose it", { skip }, async () => {
  const t = await table();
  try {
    const [a, b, c] = await Promise.all(["Ana", "Ben", "Cleo"].map((n) => t.join(n)));
    const { at } = await t.crew(a, b, c);
    assert.equal((await a.raw("POST", `${at}/votes`, { id: id(), options: [nina, nina] })).status, 400);
    const made = await a.call("POST", `${at}/votes`, { id: id(), options: [nina, red], day: soon, time: "20:00" }), v = `/chats/votes/${made.vote.id}`;
    await b.call("PUT", v, { placeKey: nina.placeKey });
    await b.call("PUT", v, { placeKey: red.placeKey });
    assert.equal((await b.raw("PUT", v, { placeKey: "nowhere" })).status, 400);
    assert.equal((await b.raw("POST", `${v}/settle`, {})).status, 403);
    await a.call("PUT", v, { placeKey: nina.placeKey });
    const tie = await a.raw("POST", `${v}/settle`, {});
    assert.deepEqual([tie.status, tie.body.code], [409, "tie"]);
    await c.call("PUT", v, { placeKey: red.placeKey });
    const won = await b.call("POST", `${v}/settle`, {});
    assert.deepEqual([won.vote.winner, won.place.day, won.place.time, won.place.wants.sort()], [red.placeKey, soon, "20:00", [b.id, c.id].sort()]);
    assert.equal((await a.raw("PUT", v, { placeKey: nina.placeKey })).status, 409);
    assert.equal((await a.raw("POST", `${v}/settle`, {})).status, 409);
    const seen = await a.call("GET", at);
    assert.deepEqual(seen.votes[0].options.map((o: Json) => o.voices.length), [1, 2]);
    await a.call("DELETE", `/chats/messages/${made.message.id}`);
    assert.equal(await t.prisma.chatVote.count({ where: { id: made.vote.id } }), 0);
  } finally { await t.done(); }
});

test("a trip: places and days only, friends add to it, and it follows its owner's changes", { skip }, async () => {
  const t = await table();
  try {
    const [a, b, c] = await Promise.all(["Ana", "Ben", "Cleo"].map((n) => t.join(n)));
    const { at } = await t.crew(a, b, c);
    const sent = await a.call("POST", `${at}/trips`, { id: id(), tripId: "trip-aaaa", trip }), card = sent.trip.id;
    assert.ok(!JSON.stringify(await b.call("GET", at)).includes("Priya loved it"));
    assert.equal((await b.call("GET", at)).trips[0].tripId, null);
    await b.call("POST", `/chats/trips/${card}/stops`, { ...red, day: "2027-03-05" });
    await b.call("POST", `/chats/trips/${card}/stops`, red);
    await c.call("POST", `/chats/trips/${card}/stops`, { placeKey: "p1", place: { name: "Taberna" } });
    const now = await a.call("GET", at);
    assert.deepEqual(now.trips[0].stops.map((s: Json) => [s.place.name, s.by, s.day]), [["Red Frog", b.id, "2027-03-05"]]);
    assert.deepEqual(now.messages.filter((m: Json) => m.kind === "stop").map((m: Json) => m.text), ["Red Frog"]);
    assert.equal((await c.raw("DELETE", `/chats/trips/${card}/stops/${red.placeKey}`)).status, 403);
    assert.equal((await a.call("PUT", "/chats/my-trips/trip-aaaa", { trip })).chats, 0);
    assert.equal((await a.call("PUT", "/chats/my-trips/trip-aaaa", { trip: { ...trip, title: "Porto" }, tripId: "trip-bbbb" })).chats, 1);
    const after = await b.call("GET", at);
    assert.deepEqual([after.trips[0].trip.title, after.trips[0].stops.length, after.messages.at(-1).kind], ["Porto", 1, "tripnew"]);
    assert.equal((await b.call("PUT", "/chats/my-trips/trip-bbbb", { trip: null })).chats, 0);
    assert.deepEqual((await a.call("GET", "/chats/my-trips/trip-bbbb")).stops.map((s: Json) => [s.place.name, s.name]), [["Red Frog", "Ben"]]);
    assert.deepEqual((await b.call("GET", "/chats/my-trips/trip-bbbb")).stops, []);
    await a.call("DELETE", `/chats/trips/${card}/stops/${red.placeKey}`);
    assert.equal((await b.call("GET", at)).messages.filter((m: Json) => m.kind === "stop").length, 0);
    await a.call("PUT", "/chats/my-trips/trip-bbbb", { trip: null });
    assert.equal((await b.call("GET", at)).trips[0].off, true);
    assert.equal((await b.raw("POST", `/chats/trips/${card}/stops`, nina)).status, 404);
  } finally { await t.done(); }
});

test("blocked: neither sees the other in the crew's chat, in words, votes, plans or alerts, and the rest goes on", { skip }, async () => {
  const t = await table();
  try {
    const [a, b, c] = await Promise.all(["Ana", "Ben", "Cleo"].map((n) => t.join(n)));
    const { at } = await t.crew(a, b, c);
    const said = await say(b, at, "Hello from Ben"), card = await b.call("POST", `${at}/places`, { id: id(), ...nina });
    const vote = await a.call("POST", `${at}/votes`, { id: id(), options: [nina, red] });
    await b.call("PUT", `/chats/votes/${vote.vote.id}`, { placeKey: red.placeKey });
    await b.call("PUT", `/chats/messages/${vote.message.id}/reaction`, { kind: "heart" });
    const rev = (await c.call("GET", at)).rev;
    // Cleo is down for Ben's place through a vote, without a word of her own about it.
    await b.call("PUT", `/chats/places/${card.place.id}/day`, { day: soon, time: null });
    await t.prisma.chatWant.create({ data: { cardId: card.place.id, userId: c.id } });
    const plans = async () => (await c.call("GET", "/chats")).plans.map((p: Json) => p.card.id);
    assert.deepEqual(await plans(), [card.place.id]);
    await c.call("POST", `/blocks/${b.id}`, {});
    assert.deepEqual(await plans(), [], "A blocked person's plan");
    const mine = await c.call("GET", at);
    assert.ok(mine.rev > rev);
    assert.ok(!JSON.stringify(mine).includes(b.id) && !JSON.stringify(mine).includes("Ben"), JSON.stringify(mine));
    assert.equal(mine.places.length, 0);
    assert.equal((await c.raw("PUT", `/chats/places/${card.place.id}/want`, { want: true })).status, 404);
    assert.equal((await c.raw("PUT", `/chats/messages/${said.message.id}/reaction`, { kind: "heart" })).status, 404);
    await say(c, at, "Only Ana hears this");
    const his = await b.call("GET", at);
    assert.ok(!JSON.stringify(his).includes(c.id) && !words(his).includes("Only Ana hears this"));
    assert.deepEqual(words(await a.call("GET", at)), ["Hello from Ben", "Only Ana hears this"]);
    await b.call("POST", `${at}/typing`);
    assert.deepEqual((await c.call("GET", at)).typers, []);
    assert.deepEqual((await a.call("GET", at)).typers, [b.id]);
    await c.raw("DELETE", `/blocks/${b.id}`);
    assert.ok(words(await c.call("GET", at)).includes("Hello from Ben"));
    // Banned: gone for everyone, and shut out.
    await t.prisma.user.update({ where: { id: b.id }, data: { bannedAt: new Date() } });
    assert.ok(!words(await a.call("GET", at)).includes("Hello from Ben"));
    assert.equal((await b.raw("GET", at)).status, 404);
  } finally { await t.done(); }
});

test("somebody in the UK: no crew chat, no crew link, and nobody can tell them anything through it", { skip }, async () => {
  const t = await table();
  try {
    const [a, b, c] = await Promise.all(["Ana", "Ben", "Cleo"].map((n) => t.join(n)));
    const { id: crewId, at } = await t.crew(a, b, c);
    await say(a, at, "Dinner?");
    await a.call("POST", `/crews/${crewId}/link`);
    const { token } = await t.prisma.crewLink.findFirstOrThrow({ where: { crewId } });
    for (const uk of [{ "x-store-country": "GBR" }, { "x-time-zone": "Europe/London" }, { "x-store-country": "" }] as Record<string, string>[]) {
      // Not saying which country is only closed for someone whose app never had chats.
      if (uk["x-store-country"] === "") await t.prisma.user.update({ where: { id: b.id }, data: { chatsAt: null } });
      const list = await b.raw("GET", "/chats", undefined, uk);
      assert.deepEqual([list.body.closed, list.body.crews, list.body.chats], [true, [], []]);
      for (const [m, p, body] of [["GET", at], ["POST", `${at}/messages`, { id: id(), text: "Hi" }], ["POST", `/chats/crews/${crewId}/join`], ["GET", `${at}/search?q=dinner`], ["POST", `${at}/votes`, { id: id(), options: [nina, red] }], ["PUT", "/chats/my-trips/trip-aaaa", { trip: null }]] as [string, string, unknown?][])
        assert.equal((await b.raw(m, p, body, uk)).status, 403, `${m} ${p} ${JSON.stringify(uk)}`);
      if (uk["x-store-country"] !== "") assert.equal((await b.raw("POST", `/crews/${crewId}/link`, {}, uk)).status, 403);
      const seen = await a.call("GET", at);
      assert.equal(seen.people.find((p: Json) => p.id === b.id).in, false);
      assert.equal((await say(a, at, "Still on")).message.kind, "text");
      if (uk["x-store-country"] !== "") await b.call("GET", "/chats");
    }
    const eve = await t.join("Eve");
    assert.equal((await eve.raw("POST", `/crew-links/${token}/join`, {}, { "x-store-country": "GBR" })).status, 404);
    assert.equal((await eve.raw("POST", `/crew-links/${token}/join`, {}, { "x-time-zone": "Europe/Jersey" })).status, 404);
    assert.equal(await t.prisma.crewMember.count({ where: { crewId, userId: eve.id } }), 0);
    // The rest of the crew works from there, and going is always possible.
    assert.equal((await b.raw("GET", `/crews/${crewId}`, undefined, { "x-store-country": "GBR" })).status, 200);
    assert.equal((await b.raw("POST", `/chats/crews/${crewId}/leave`, {}, { "x-store-country": "GBR" })).status, 204);
  } finally { await t.done(); }
});

test("somebody through the link isn't in the chat, and somebody taken out can't come back by themselves", { skip }, async () => {
  const t = await table();
  try {
    const [a, b, eve] = await Promise.all(["Ana", "Ben", "Eve"].map((n) => t.join(n)));
    const { id: crewId, at } = await t.crew(a, b);
    await say(b, at, "Secret");
    await b.call("POST", `/crews/${crewId}/link`);
    const { token } = await t.prisma.crewLink.findFirstOrThrow({ where: { crewId } });
    assert.equal((await eve.raw("GET", at)).status, 404);
    await eve.call("POST", `/crew-links/${token}/join`);
    assert.equal((await eve.call("GET", at)).joined, false);
    await eve.call("POST", `/chats/crews/${crewId}/join`);
    assert.deepEqual(words(await eve.call("GET", at)), []);
    await say(eve, at, "Hello all");
    assert.equal((await b.call("GET", `/crews/${crewId}`)).yours, false);
    assert.equal((await b.raw("PUT", `/crews/${crewId}`, { removeIds: [eve.id] })).status, 403);
    assert.equal((await a.call("GET", `/crews/${crewId}`)).yours, true);
    await a.call("PUT", `/crews/${crewId}`, { removeIds: [eve.id] });
    assert.equal((await eve.raw("GET", at)).status, 404);
    assert.equal((await eve.raw("POST", `${at}/messages`, { id: id(), text: "Hey" })).status, 404);
    assert.ok((await eve.raw("POST", `/crew-links/${token}/join`)).status >= 400);
    // Ben is Eve's friend now, and still can't put Eve back. Ana can.
    await b.call("PUT", `/crews/${crewId}`, { addIds: [eve.id] });
    assert.equal(await t.prisma.crewMember.count({ where: { crewId, userId: eve.id } }), 0);
    await t.befriend(a, eve);
    await a.call("PUT", `/crews/${crewId}`, { addIds: [eve.id] });
    assert.equal(await t.prisma.crewMember.count({ where: { crewId, userId: eve.id } }), 1);
    const gone = (await a.call("GET", at)).people.find((p: Json) => p.id === eve.id);
    assert.equal(gone.in, false);
  } finally { await t.done(); }
});

test("the number on the icon, a silenced crew, what's put on the list, and reporting a crew", { skip }, async () => {
  const t = await table();
  try {
    const { waitingFor } = await import("../server/src/lib/chats.ts");
    const [a, b, eve] = await Promise.all(["Ana", "Ben", "Eve"].map((n) => t.join(n)));
    const { id: crewId, at } = await t.crew(a, b);
    assert.equal(await waitingFor(b.id), 0);
    await a.call("POST", `/crews/${crewId}/list`, red);
    assert.equal(await waitingFor(b.id), 0);
    assert.equal((await b.call("GET", at)).messages.at(-1).text, "Red Frog");
    const m = await say(a, at, "Here?");
    assert.equal(await waitingFor(b.id), 1);
    await b.call("PUT", `/chats/crews/${crewId}/mute`, { muted: true });
    assert.equal(await waitingFor(b.id), 0);
    assert.equal((await b.call("GET", at)).muted, true);
    await b.call("PUT", `/chats/crews/${crewId}/mute`, { muted: false });
    await b.call("POST", `${at}/read`, { upTo: m.message.id });
    assert.equal(await waitingFor(b.id), 0);
    assert.deepEqual((await a.call("GET", at)).reads.map((r: Json) => r.by), [b.id]);
    assert.equal((await eve.raw("POST", "/reports", { crewId, reason: "other" })).status, 404);
    await b.call("POST", "/reports", { crewId, reason: "other" });
    const r = await t.prisma.contentReport.findFirstOrThrow({ where: { crewId } });
    assert.match(r.commentText!, /Thursday lot\nAna: Here\?/);
    // Sent twice at once with bad signal: said once.
    const twice = { id: id(), text: "Once" };
    await Promise.all([1, 2, 3].map(() => a.raw("POST", `${at}/messages`, twice)));
    assert.equal(words(await b.call("GET", at)).filter((w: string) => w === "Once").length, 1);
    // A message nobody else needs any more: the chat stays, and everyone's still in it.
    for (const x of (await a.call("GET", at)).messages.filter((x: Json) => x.mine && x.kind === "text")) await a.call("DELETE", `/chats/messages/${x.id}`);
    assert.equal((await b.call("GET", at)).joined, true);
  } finally { await t.done(); }
});
