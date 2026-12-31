import assert from "node:assert/strict";
import test from "node:test";

// Typed onto a visit by name, then on Chili: the visit has to find them, however they became friends.
// Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;

type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { outingsRouter } = await import("../server/src/routes/outings.ts");
  const { growthRouter } = await import("../server/src/routes/growth.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/native", nativeRouter);
  app.use("/native", outingsRouter);
  app.use("/native", growthRouter);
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


/** Their own invite link, as the app sends it on: code and key. */
async function link(t: Awaited<ReturnType<typeof table>>, id: string, code: string) {
  const { inviteKey } = await import("../server/src/lib/inviteKey.ts");
  await t.prisma.user.update({ where: { id }, data: { friendCode: code } });
  return { code, key: inviteKey(id) };
}
const code = () => `T${Math.random().toString(36).slice(2, 8).toUpperCase().replace(/[^A-Z0-9]/g, "X")}1`;
const names = (o: Json) => [...o.people.map((p: Json) => p.name), ...o.guests].sort();

test("named before joining, joined through a plain invite link: asked, not lost", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera"] });
    const bill = { currency: "S$", total: 90, mode: "amount", parts: [{ userId: a.id, value: 30 }, { userId: g.id, value: 20 }, { name: "Meera", value: 40 }] };
    await a.tag("d1", { friendIds: [g.id], guests: ["Meera"], bill });
    const m = await t.join("Meera Shah");
    assert.equal((await m.call("POST", "/friends/invite", await link(t, a.id, code()))).status, "friends");
    const { invites } = await m.waiting();
    assert.equal(invites.length, 1);
    assert.equal(invites[0].invitedBy.id, a.id);
    // Still a question: the bill isn't theirs to see until they say yes.
    assert.equal(invites[0].you.accepted, false);
    assert.equal(invites[0].bill ?? null, null);
    const o = (await a.call("GET", `/outings/${invites[0].id}`)).outing;
    assert.deepEqual(names(o), ["Meera Shah", "Priya Rao"]);
    assert.equal(o.bill.parts.find((p: Json) => p.userId === m.id).value, 40);
    assert.deepEqual((await a.visits())[0].withNames.sort(), ["Meera Shah", "Priya"]);
    // 1.3.5 sends everything it knew again with the next edit: nobody goes, nobody shows twice.
    const again = (await a.tag("d1", { friendIds: [g.id], guests: ["Meera"], bill })).outing;
    assert.deepEqual(names(again), ["Meera Shah", "Priya Rao"]);
    assert.equal((await m.waiting()).invites.length, 1);
    const yes = (await m.call("POST", `/outings/${o.id}/accept`)).outing;
    assert.equal(yes.bill.total, 90);
    await m.log("m1", { outingId: o.id, verdict: 5 });
    assert.equal((await m.waiting()).outings.length, 1);
    assert.equal((await m.visits()).length, 1);
  } finally { await t.done(); }
});

test("two people at the table add them, the other friend first: one invitation, whoever comes first", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera"] });
    const o = (await a.tag("d1", { friendIds: [g.id], guests: ["Meera"] })).outing;
    await g.log("g1", { outingId: o.id });
    const m = await t.join("Meera Shah");
    const [viaG, viaA] = [await link(t, g.id, code()), await link(t, a.id, code())];
    await m.call("POST", "/friends/invite", viaG);
    assert.equal((await m.waiting()).invites.length, 1);
    await m.call("POST", "/friends/invite", viaA);
    const w = await m.waiting();
    assert.equal(w.invites.length, 1);
    assert.deepEqual(names(w.invites[0]), ["Ana Wee", "Priya Rao"]);
    // Both at the very same moment, for somebody else.
    const o2 = (await a.tag("d1", { friendIds: [g.id, m.id], guests: ["Zoe"] })).outing;
    const z = await t.join("Zoe Lim");
    await Promise.all([z.call("POST", "/friends/invite", viaG), z.call("POST", "/friends/invite", viaA)]);
    assert.equal((await z.waiting()).invites.length, 1);
    assert.deepEqual(names((await a.call("GET", `/outings/${o2.id}`)).outing), ["Meera Shah", "Priya Rao", "Zoe Lim"]);
  } finally { await t.done(); }
});

test("a friend who was only tagged and never said yes doesn't bring anybody in", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera"] });
    await a.tag("d1", { friendIds: [g.id], guests: ["Meera"] });
    const m = await t.join("Meera Shah");
    await m.call("POST", "/friends/invite", await link(t, g.id, code()));
    assert.equal((await m.waiting()).invites.length, 0);
    await m.call("POST", "/friends/invite", await link(t, a.id, code()));
    assert.equal((await m.waiting()).invites.length, 1);
  } finally { await t.done(); }
});

test("by friend code, there once the request is answered; also when nobody at the table had Chili yet", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee");
    // 1.3.5 with only names: the visit was never a shared one.
    await a.log("d1", { withNames: ["Meera"] });
    assert.equal((await a.tag("d1", { friendIds: [], guests: ["Meera"] })).outing, null);
    await a.log("d2", { withNames: ["Meera"], justMe: true });
    const m = await t.join("Meera Shah"), { code: c } = await link(t, a.id, code());
    assert.equal((await m.call("POST", "/friends/invite", { code: c })).status, "requested");
    assert.equal((await m.waiting()).invites.length, 0);
    await a.call("POST", `/friends/${m.id}/accept`, undefined, 204);
    const { invites } = await m.waiting();
    assert.equal(invites.length, 1, "the visit, and never the one that's just theirs");
    assert.equal(invites[0].invitedBy.id, a.id);
    // The other way round: they're asked, and say yes.
    const b = await t.join("Ben Tan");
    await b.log("b1", { withNames: ["Meera Shah"] });
    await b.call("POST", `/friends/${m.id}/request`);
    await m.call("POST", `/friends/${b.id}/accept`, undefined, 204);
    assert.equal((await m.waiting()).invites.length, 2);
  } finally { await t.done(); }
});

test("never a guess: a nickname, two people with the name, another surname", { skip }, async () => {
  const t = await table();
  try {
    const { unsurePlace } = await import("../server/src/lib/waitingNames.ts");
    for (const [typed, others] of [["Aunty", []], ["Meera Kumar", []], ["Meera", ["Meera Iyer"]]] as [string, string[]][]) {
      const a = await t.join(`Ana ${typed}`), g = await t.join(`Priya ${typed}`);
      await t.befriend(a, g);
      for (const n of others) await t.befriend(a, await t.join(n));
      const k = `n-${typed.replace(/\W/g, "")}`;
      await a.log(k, { withNames: [`Priya ${typed}`, typed] });
      const o = (await a.tag(k, { friendIds: [g.id], guests: [typed] })).outing;
      const m = await t.join(`Meera Shah${others.length ? " " : ""}`);
      await m.call("POST", "/friends/invite", await link(t, a.id, code()));
      assert.equal((await m.waiting()).invites.length, 0, typed);
      assert.equal(await unsurePlace(a.id, m.id), null, `${typed}: nobody is asked either`);
      // What 1.3.5 sends once they edit it: the name off, the friend on.
      const now = (await a.tag(k, { friendIds: [g.id, m.id], guests: [] })).outing;
      assert.equal(now.id, o.id);
      assert.equal(now.guests.length, 0);
      assert.equal((await m.waiting()).invites.length, 1);
      assert.equal(await unsurePlace(a.id, m.id), null);
      await t.prisma.user.update({ where: { id: m.id }, data: { email: `${m.key(k)}@example.com` } });
      await t.prisma.user.updateMany({ where: { id: g.id }, data: {} });
      for (const n of others) await t.prisma.user.updateMany({ where: { displayName: n }, data: { displayName: "Nobody" } });
    }
  } finally { await t.done(); }
});

test("friends already when this went out: there the next time they open Chili", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera"] });
    await a.tag("d1", { friendIds: [g.id], guests: ["Meera"] });
    const m = await t.join("Meera Shah");
    await t.befriend(m, a);   // straight into the table: nothing ran
    assert.equal((await m.waiting()).invites.length, 1);
    // A name typed when they were friends already is somebody else.
    await a.log("d2", { withNames: ["Priya", "Meera"] });
    await a.tag("d2", { friendIds: [g.id], guests: ["Meera"] });
    assert.equal((await m.waiting()).invites.length, 1);
  } finally { await t.done(); }
});

test("a no gives the name back, with its share, and isn't asked again", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera"] });
    const o = (await a.tag("d1", { friendIds: [g.id], guests: ["Meera"], bill: { currency: "S$", total: 60, mode: "percent", parts: [{ userId: a.id, value: 50 }, { name: "Meera", value: 50 }] } })).outing;
    const m = await t.join("Meera Shah");
    await m.call("POST", "/friends/invite", await link(t, a.id, code()));
    await m.call("POST", `/outings/${o.id}/decline`, undefined, 204);
    assert.equal((await m.waiting()).invites.length, 0);
    const now = (await a.call("GET", `/outings/${o.id}`)).outing;
    assert.deepEqual(names(now), ["Meera", "Priya Rao"]);
    assert.deepEqual(now.bill.parts.find((p: Json) => p.name), { name: "Meera", value: 50 });
    assert.deepEqual((await a.visits())[0].withNames, ["Priya", "Meera"]);
    // An edit afterwards keeps the name, and doesn't ask them again.
    assert.deepEqual(names((await a.tag("d1", { friendIds: [g.id], guests: ["Meera"] })).outing), ["Meera", "Priya Rao"]);
    assert.equal((await m.waiting()).invites.length, 0);
  } finally { await t.done(); }
});

test("the visit's own link still says yes, also after they were offered it by name; a block is never crossed", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera", "Zoe"] });
    const o = (await a.tag("d1", { friendIds: [g.id], guests: ["Meera", "Zoe"] })).outing;
    const url = async (name: string) => (await a.call("POST", `/outings/by-visit/${a.key("d1")}/guest-link`, { name })).url.split("/").pop();
    const forMeera = await url("Meera"), forZoe = await url("Zoe");
    const m = await t.join("Meera Shah");
    await m.call("POST", "/friends/invite", await link(t, a.id, code()));
    assert.equal((await m.waiting()).invites[0].you.accepted, false);
    assert.equal((await m.call("POST", `/outings/claim/${forMeera}`)).outing.you.accepted, true);
    const z = await t.join("Zoe Lim");
    assert.equal((await z.call("POST", `/outings/claim/${forZoe}`)).outing.you.accepted, true);
    assert.equal((await z.waiting()).invites.length, 1);
    // Somebody at the table has blocked the newcomer.
    await g.log("g1", { outingId: o.id });
    await a.tag("d1", { friendIds: [g.id, m.id, z.id], guests: ["Kim"] });
    const k = await t.join("Kim Ho");
    await g.call("POST", `/blocks/${k.id}`, undefined, 204);
    await k.call("POST", "/friends/invite", await link(t, a.id, code()));
    assert.equal((await k.waiting()).invites.length, 0);
  } finally { await t.done(); }
});

/** The questions in the app, as "visit: is <person> your <name>". */
const asks = async (p: Awaited<ReturnType<Awaited<ReturnType<typeof table>>["join"]>>) => ((await p.call("GET", "/outings")).who as Json[]).map((q) => `${q.person.name} = ${q.name}`);
const say = (p: any, q: Json, yes: boolean, status = 200) => p.call("POST", "/outings/who", { clientKey: q.clientKey, name: q.name, personId: q.person.id, yes }, status);

test("Is Meera Shah the mshah99 at your dinner? Yes: they're asked, with the bill share moved over", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya Rao", "mshah99"] });
    const o = (await a.tag("d1", { friendIds: [g.id], guests: ["mshah99"], bill: { currency: "S$", total: 60, mode: "percent", parts: [{ userId: a.id, value: 50 }, { name: "mshah99", value: 50 }] } })).outing;
    await g.log("g1", { outingId: o.id, withNames: ["Ana Wee"] });
    assert.deepEqual(await asks(a), []);
    const m = await t.join("Meera Shah");
    await t.prisma.user.update({ where: { id: m.id }, data: { username: "mshah99" } });
    await m.call("POST", "/friends/invite", await link(t, a.id, code()));
    assert.deepEqual(await asks(a), ["Meera Shah = mshah99"]);
    assert.deepEqual(await asks(g), [], "only whoever typed it is asked");
    assert.deepEqual(await asks(m), []);
    assert.equal((await m.waiting()).invites.length, 0);
    const [q] = (await a.call("GET", "/outings")).who;
    assert.equal(q.place, "Orto");
    // Nobody else can answer it, and only the open question can be answered.
    await say(g, q, true, 409);
    await say(a, { ...q, name: "Priya Rao" }, true, 409);
    await say(a, { ...q, person: { id: g.id } }, true, 409);
    const done = await say(a, q, true);
    assert.deepEqual(names(done.outing), ["Meera Shah", "Priya Rao"]);
    assert.equal(done.outing.people.find((p: Json) => p.id === m.id).was, "mshah99");
    assert.deepEqual(done.who, []);
    const { invites } = await m.waiting();
    assert.equal(invites.length, 1);
    assert.equal(invites[0].you.accepted, false);
    assert.equal(invites[0].bill ?? null, null);
    assert.equal((await a.call("GET", `/outings/${o.id}`)).outing.bill.parts.find((p: Json) => p.userId === m.id).value, 50);
    await say(a, q, true, 409);
    // It wasn't them after all: the name's back, and it isn't asked about them again.
    await m.call("POST", `/outings/${o.id}/decline`, undefined, 204);
    assert.deepEqual(names((await a.call("GET", `/outings/${o.id}`)).outing), ["Priya Rao", "mshah99"]);
    assert.deepEqual(await asks(a), []);
  } finally { await t.done(); }
});

test("a no closes the name: the next friend is never tried on it", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee");
    await a.log("d1", { withNames: ["oscar_k"] });
    await a.log("d2", { withNames: ["Oscar_K"] });
    const p = await t.join("Lena Rao"), c = await t.join("Nils Rao"), l = await link(t, a.id, code());
    await t.prisma.user.update({ where: { id: p.id }, data: { username: "oscar_k" } });
    for (const x of [p, c]) await x.call("POST", "/friends/invite", l);
    assert.deepEqual((await asks(a)).map((x) => x.toLowerCase()), ["lena rao = oscar_k"]);
    const [q] = (await a.call("GET", "/outings")).who;
    assert.deepEqual((await say(a, q, false)).who, []);
    assert.deepEqual(await asks(a), []);
  } finally { await t.done(); }
});

test("never Is Nils Oscar? A new friend is only ever matched with their own name", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), old = await t.join("Priya Rao");
    await t.befriend(a, old);
    await a.log("alone", { withNames: ["Oscar"] });
    await a.log("mum", { withNames: ["Aunty", "Oscar", "Anu", "Rao"] });
    await a.log("shared", { withNames: ["Priya Rao", "Oscar"] });
    await a.tag("shared", { friendIds: [old.id], guests: ["Oscar"] });
    await a.log("real", { withNames: ["Freya"] });
    const l = await link(t, a.id, code());
    for (const n of ["Nils", "Lena", "vera", "Hugo", "Oskar", "Kim Rao", "Oscarina"]) {
      const x = await t.join(n);
      await x.call("POST", "/friends/invite", l);
      assert.deepEqual(await asks(a), [], n);
      assert.equal((await x.waiting()).invites.length, 0, n);
    }
    // The real ones: no question for whoever typed it, and they're asked if they were there.
    const an = await t.join("Freya Holm");
    await an.call("POST", "/friends/invite", l);
    assert.equal((await an.waiting()).invites.length, 1);
    const pr = await t.join("Oscar Lund");
    await pr.call("POST", "/friends/invite", l);
    assert.equal((await pr.waiting()).invites.length, 3);
    assert.deepEqual(await asks(a), []);
  } finally { await t.done(); }
});

test("who isn't asked about: somebody on Chili before the visit, another surname, a name three friends have", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), early = await t.join("Early Bird");
    for (const n of ["Tom Lee", "Tom Ong"]) await t.befriend(a, await t.join(n));
    await a.log("d1", { withNames: ["Tom", "Kim Baker", "Early"] });
    await t.befriend(a, early);
    const l = await link(t, a.id, code());
    for (const n of ["Tom Tan", "Kim Shah"]) await (await t.join(n)).call("POST", "/friends/invite", l);
    assert.deepEqual(await asks(a), []);
  } finally { await t.done(); }
});

test("coming in on a link: the visit's own link works at sign-in, an invite asks at once, and the card still makes them friends", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Aunty"] });
    await a.tag("d1", { friendIds: [g.id], guests: ["Aunty"] });
    const token = (await a.call("POST", `/outings/by-visit/${a.key("d1")}/guest-link`, { name: "Aunty" })).url.split("/").pop();
    const m = await t.join("Meera Shah");
    await m.call("POST", "/me/source", { source: "guest", ref: token }, 204);
    assert.equal((await m.waiting()).invites.length, 1);
    assert.deepEqual((await a.call("GET", "/friends")).friends.map((f: Json) => f.name).sort(), ["Meera Shah", "Priya Rao"]);
    // The app opens the same link at the end of setup: still fine.
    assert.equal((await m.call("POST", `/outings/claim/${token}`)).outing.you.accepted, true);

    const l = await link(t, a.id, code()), z = await t.join("Zoe Lim");
    await z.call("POST", "/me/source", { source: "invite", ref: l.code }, 204);
    const fr = await a.call("GET", "/friends");
    assert.deepEqual(fr.incoming.map((f: Json) => f.name), ["Zoe Lim"], "a code is no key: Ana is asked");
    assert.ok(!fr.friends.some((f: Json) => f.name === "Zoe Lim"));
    assert.equal((await z.call("POST", "/friends/invite", l)).status, "friends");
    assert.deepEqual((await a.call("GET", "/friends")).incoming, []);
    // Both in the same moment, as the next app sends them: one friendship, nothing left to answer.
    for (let i = 0; i < 8; i++) {
      const p = await t.join(`Pat${i} Lee`);
      await Promise.all([p.call("POST", "/friends/invite", l), p.call("POST", "/me/source", { source: "invite", ref: l.code }, 204)]);
      assert.equal(await t.prisma.friendship.count({ where: { OR: [{ requesterId: p.id }, { addresseeId: p.id }] } }), 1);
    }
    assert.deepEqual((await a.call("GET", "/friends")).incoming, []);
    // Ana was quicker: her yes is enough, and the card later changes nothing.
    const k = await t.join("Kim Ho");
    await k.call("POST", "/me/source", { source: "invite", ref: l.code }, 204);
    await a.call("POST", `/friends/${k.id}/accept`, undefined, 204);
    assert.equal((await k.call("POST", "/friends/invite", l)).status, "friends");
    // Not twice, not a week later, not across a block.
    const b = await t.join("Bo Ng");
    await a.call("POST", `/blocks/${b.id}`, undefined, 204);
    await b.call("POST", "/me/source", { source: "invite", ref: l.code }, 204);
    const old = await t.join("Old Hand");
    await t.prisma.user.update({ where: { id: old.id }, data: { createdAt: new Date(Date.now() - 8 * 86_400_000) } });
    await old.call("POST", "/me/source", { source: "invite", ref: l.code }, 204);
    assert.deepEqual((await a.call("GET", "/friends")).incoming, []);
  } finally { await t.done(); }
});

test("the pulse beats when something about your people changes, and only then", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao"), x = await t.join("Xi Stranger");
    let last = "";
    const beat = async (p: any) => (await p.call("GET", "/pulse")).stamp as string;
    const changed = async (what: string, yes = true) => { const now = await beat(a); assert.equal(now !== last, yes, what); last = now; };
    last = await beat(a);
    await changed("nothing", false);
    await g.call("POST", `/friends/${a.id}/request`); await changed("asked");
    await a.call("POST", `/friends/${g.id}/accept`, undefined, 204); await changed("friends");
    await g.log("g1"); await changed("a friend's visit");
    await x.log("x1"); await changed("a stranger's visit", false);
    await g.log("g2", { justMe: true }); await changed("one that's just theirs", false);
    const o = (await g.tag("g1", { friendIds: [a.id] })).outing; await changed("tagged");
    await a.call("POST", `/outings/${o.id}/accept`); last = await beat(a);
    await g.tag("g1", { friendIds: [a.id], guests: ["Zed"] }); await changed("edited");
    await g.call("DELETE", `/visits/${g.key("g1")}`, undefined, 200).catch(() => g.call("DELETE", `/visits/${g.key("g1")}`, undefined, 204)); await changed("deleted");
    await g.call("DELETE", `/friends/${a.id}`, undefined, 204); await changed("not friends any more");
  } finally { await t.done(); }
});

test("while the question waits: the day changes, the name comes off, the visit goes, a friend leaves", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), g = await t.join("Priya Rao");
    await t.befriend(a, g);
    await a.log("d1", { withNames: ["Priya", "Meera"] });
    const o = (await a.tag("d1", { friendIds: [g.id], guests: ["Meera"] })).outing;
    const m = await t.join("Meera Shah"), l = await link(t, a.id, code());
    // Straight from the App Store, no link at all: found by name, asked, answered.
    await m.call("POST", `/friends/${a.id}/request`);
    assert.equal((await m.waiting()).invites.length, 0);
    await a.call("POST", `/friends/${m.id}/accept`, undefined, 204);
    assert.equal((await m.waiting()).invites.length, 1);
    // The day changes while she hasn't answered.
    await a.log("d1", { withNames: ["Priya", "Meera"], visitDate: "2026-12-20T19:00:00.000Z" });
    await a.tag("d1", { friendIds: [g.id], guests: ["Meera"] });
    const [inv] = (await m.waiting()).invites;
    assert.equal(String(inv.visitDate).slice(0, 10), "2026-12-20");
    // Ana takes her off (1.3.6 says who): the question goes, and nothing offers it again.
    await a.tag("d1", { friendIds: [g.id], guests: [], takenOff: [m.id], namesOff: ["Meera"] });
    assert.equal((await m.waiting()).invites.length, 0);
    assert.equal((await m.waiting()).invites.length, 0);
    // Put back, said yes, then Ana deletes hers: Priya never joined and Meera hasn't rated, so nothing's left to ask.
    await a.tag("d1", { friendIds: [g.id, m.id], guests: [] });
    assert.equal((await m.waiting()).invites.length, 1);
    await m.call("POST", `/outings/${o.id}/accept`);
    await a.call("DELETE", `/visits/${a.key("d1")}`, undefined, 204);
    assert.equal((await m.waiting()).invites.length, 0);
    await m.call("GET", `/outings/${o.id}`, undefined, 404);
    // Not friends any more: the question stands, because the visit did happen. Only a block takes it away.
    await a.log("d3", { withNames: ["Zoe"] });
    const z = await t.join("Zoe Lim");
    await z.call("POST", "/friends/invite", l);
    assert.equal((await z.waiting()).invites.length, 1);
    await z.call("DELETE", `/friends/${a.id}`, undefined, 204);
    assert.equal((await z.waiting()).invites.length, 1);
    await z.call("POST", `/blocks/${a.id}`, undefined, 204);
    assert.equal((await z.waiting()).invites.length, 0);
  } finally { await t.done(); }
});

test("a tag sent four times at once is one shared visit and one question; somebody who takes theirs off keeps their name on the bill", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), b = await t.join("Priya Rao");
    await t.befriend(a, b);
    await a.log("d1", { withNames: ["Priya"] });
    const bill = { currency: "SGD", mode: "even", total: 100, parts: [{ userId: a.id }, { userId: b.id }] };
    const all = await Promise.all([1, 2, 3, 4].map(() => a.tag("d1", { friendIds: [b.id], bill, paidBy: a.id })));
    assert.equal(new Set(all.map((x) => x.outing.id)).size, 1);
    assert.equal((await b.waiting()).invites.length, 1);
    assert.equal(await t.prisma.outing.count({ where: { creatorId: a.id } }), 1, "a spare one left behind");
    await b.call("POST", `/outings/${all[0].outing.id}/accept`);
    await b.log("mine", { outingId: all[0].outing.id });
    await b.call("DELETE", `/visits/${b.key("mine")}`, undefined, 204);
    const mine = (await a.call("GET", `/outings/${all[0].outing.id}`)).outing;
    assert.equal(mine.shares.find((s: Json) => s.userId === b.id).name, "Priya");
    assert.ok(!mine.people.some((p: Json) => p.id === b.id), "still at the table");
  } finally { await t.done(); }
});

test("a friend's number of places is right after each visit, a deleted one, a Just me and with two time zones", { skip }, async () => {
  const t = await table();
  try {
    const a = await t.join("Ana Wee"), b = await t.join("Priya Rao");
    await t.befriend(a, b);
    const spots = async (q = "") => (await a.call("GET", `/friends${q}`)).friends[0].spots;
    const bar = { ...cafe, applePlaceId: "bar", key: "bar", name: "Duxton Cellar" };
    assert.equal(await spots(), 0); assert.equal(await spots(), 0);
    await b.log("1"); assert.equal(await spots(), 1); assert.equal(await spots("?tz=Asia/Dubai"), 1);
    await b.log("2", { place: bar }); assert.equal(await spots(), 2); assert.equal(await spots("?tz=Asia/Dubai"), 2);
    await b.log("2", { place: bar, justMe: true }); assert.equal(await spots(), 1);
    await b.log("2", { place: bar, justMe: false }); assert.equal(await spots(), 2);
    await b.call("DELETE", `/visits/${b.key("1")}`, undefined, 204); assert.equal(await spots(), 1);
    await b.log("2", { place: cafe }); assert.equal(await spots(), 1);
  } finally { await t.done(); }
});
