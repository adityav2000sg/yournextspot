import assert from "node:assert/strict";
import crypto from "node:crypto";
import http2 from "node:http2";
import test from "node:test";
import type { AddressInfo } from "node:net";

// Before anything of the server is loaded: it looks for the key once.
Object.assign(process.env, { APNS_KEY_ID: "KEY", APNS_KEY: crypto.generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }) });

test("a plan is ahead until its hour, or until its day is over", { skip: !process.env.DATABASE_URL }, async () => {
  const { stillAhead } = await import("../server/src/lib/chats.ts");
  const now = new Date("2027-01-02T15:30:00Z"); // 19:30 in Dubai, 23:30 in Singapore
  assert.equal(stillAhead("2027-01-02", "20:00", "Asia/Dubai", now), true);
  assert.equal(stillAhead("2027-01-02", "19:00", "Asia/Dubai", now), false);
  assert.equal(stillAhead("2027-01-02", null, "Asia/Singapore", now), true);
  assert.equal(stillAhead("2027-01-01", null, "Asia/Singapore", now), false);
  assert.equal(stillAhead("2027-01-02", "20:00", null, now), true);
  assert.equal(stillAhead("2027-01-01", "20:00", "nowhere", now), false);
});

// A plan taken back: the friend hears it, once, and only when there was a day still to come. With a stand-in for Apple.
test("calling off a plan tells the other one", { skip: !process.env.DATABASE_URL }, async () => {
  const got: { title: string; body: string }[] = [];
  const apple = http2.createServer((req, res) => {
    let body = "";
    req.on("data", (c) => { body += c; }).on("end", () => { got.push(JSON.parse(body).aps.alert); res.end(); });
  }).listen(0);
  const open: http2.ServerHttp2Session[] = [];
  apple.on("session", (s) => open.push(s));
  const { prisma } = await import("../server/src/prisma.ts");
  const { hosts } = await import("../server/src/lib/push.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { chatsRouter } = await import("../server/src/routes/chats.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  const { default: express } = await import("express");
  hosts.sandbox = `http://127.0.0.1:${(apple.address() as AddressInfo).port}`;
  const app = express().use(express.json()).use(chatsRouter), server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`, tag = `off-${Date.now()}`;
  const people = await Promise.all(["Ana", "Ben"].map((n) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: n } })));
  const [ana, ben] = people;
  const call = async (u: typeof ana, method: string, path: string, body?: unknown) => {
    const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${signToken({ userId: u.id, email: u.email! })}`, "content-type": "application/json", "x-store-country": "SGP", "x-time-zone": "Asia/Singapore" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    assert.ok(r.status < 300, `${method} ${path}: ${r.status}`);
    return r.status === 204 ? {} : r.json() as Promise<any>;
  };
  // Alerts go out after the answer: a moment for them to come, or not.
  const heard = async (n: number) => { for (let i = 0; i < 40 && got.length < n; i++) await new Promise((r) => setTimeout(r, 50)); await new Promise((r) => setTimeout(r, 200)); return got.splice(0); };
  let k = 0;
  const plan = async (day: string | null, time: string | null) => {
    const id = `${tag}-${k++}`;
    const { place } = await call(ben, "POST", `/chats/with/${ana.id}/places`, { id, placeKey: "kinoya", place: { name: "Kinoya", city: "Dubai" } });
    if (day) await call(ben, "PUT", `/chats/places/${place.id}/day`, { day, time });
    await heard(day ? 2 : 1);
    return id;
  };
  const later = new Date(Date.now() + 9 * 86_400_000).toISOString().slice(0, 10), before = new Date(Date.now() - 3 * 86_400_000).toISOString().slice(0, 10);
  try {
    await befriend(ana.id, ben.id);
    await call(ana, "GET", "/chats"); await call(ben, "GET", "/chats");
    await prisma.pushToken.createMany({ data: people.map((p) => ({ token: `${tag}-${p.displayName}`, userId: p.id, sandbox: true })) });
    const { dayWords } = await import("../server/src/lib/chats.ts");
    const a = await plan(later, "20:00");
    await call(ben, "DELETE", `/chats/messages/${a}`);
    assert.deepEqual(await heard(1), [{ title: "Ben called off Kinoya", body: dayWords(later, "20:00", "en") }]);
    await call(ben, "DELETE", `/chats/messages/${a}`);
    assert.deepEqual(await heard(0), [], "Told twice");
    await call(ben, "DELETE", `/chats/messages/${await plan(null, null)}`);
    assert.deepEqual(await heard(0), [], "No day, no plan");
    await call(ben, "DELETE", `/chats/messages/${await plan(before, null)}`);
    assert.deepEqual(await heard(0), [], "It was days ago");
    // Off by the one who didn't send it: the place stays, with a line that says who, and the other one hears it once.
    const kinds = async () => (await prisma.chatMessage.findMany({ where: { room: { seats: { some: { userId: ana.id } } } }, orderBy: { createdAt: "asc" } })).map((m) => `${m.kind}:${m.userId === ana.id ? "ana" : "ben"}`);
    const card = async (day: string) => { await plan(day, "20:00"); return (await prisma.chatPlace.findFirstOrThrow({ where: { room: { seats: { some: { userId: ana.id } } } }, orderBy: { id: "desc" } })).id; };
    const b = await card(later);
    // Agreed: on the list for whoever said yes, and only for them.
    const plans = async (u: typeof ana) => (await call(u, "GET", "/chats")).plans.map((p: any) => [p.chat, p.card.id, p.card.day, p.card.time]);
    assert.deepEqual(await plans(ben), [[ana.id, b, later, "20:00"]]);
    assert.deepEqual(await plans(ana), [], "She hasn't said yes");
    await call(ana, "PUT", `/chats/places/${b}/want`, { want: true });
    // The day stands already: she's coming, and nobody is told to pick one.
    assert.deepEqual(await heard(1), [{ title: "Ana is coming", body: `Kinoya, ${dayWords(later, "20:00", "en")}` }]);
    assert.equal((await call(ben, "GET", "/chats")).chats[0].last.coming, true);
    assert.deepEqual(await plans(ana), [[ben.id, b, later, "20:00"]]);
    await call(ana, "PUT", `/chats/places/${b}/day`, { day: null, time: null });
    assert.deepEqual(await heard(1), [{ title: "Ana called off Kinoya", body: dayWords(later, "20:00", "en") }]);
    assert.deepEqual(await kinds(), ["place:ben", "want:ana", "off:ana"]);
    assert.deepEqual(await plans(ben), [], "Called off, still on the list");
    await call(ana, "PUT", `/chats/places/${b}/day`, { day: null, time: null });
    assert.deepEqual(await heard(0), [], "Told twice about the same plan");
    // Another day takes the line's place.
    await call(ben, "PUT", `/chats/places/${b}/day`, { day: later, time: null });
    await heard(1);
    assert.deepEqual(await kinds(), ["place:ben", "want:ana", "day:ben"]);
    // The night has been, and they didn't go: nothing to tell.
    await call(ben, "PUT", `/chats/places/${b}/day`, { day: before, time: null });
    await heard(1);
    await call(ben, "PUT", `/chats/places/${b}/day`, { day: null, time: null });
    assert.deepEqual(await heard(0), [], "It was days ago, and nobody went");
    assert.deepEqual(await kinds(), ["place:ben", "want:ana"]);
    assert.deepEqual(await plans(ben), []);
  } finally {
    await prisma.chatRoom.deleteMany({ where: { seats: { some: { userId: { in: people.map((p) => p.id) } } } } });
    await prisma.user.deleteMany({ where: { id: { in: people.map((p) => p.id) } } });
    await prisma.$disconnect();
    server.closeAllConnections(); server.close();
    open.forEach((s) => s.destroy()); apple.close();
  }
});
