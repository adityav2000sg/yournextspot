import assert from "node:assert/strict";
import test from "node:test";
import { CODE_TRIES, MAX_CODE_LENGTH, friendCodeFor } from "../server/src/lib/friendCodes.ts";

test("friend codes: random digits, longer on crowded names, random letters after that", () => {
  assert.match(friendCodeFor("Aditya V", 0), /^ADITYA\d{4}$/);
  assert.match(friendCodeFor("Aditya V", 3), /^ADITYA\d{5}$/);
  assert.match(friendCodeFor("Aditya V", 6), /^ADITY\d{6}$/);
  assert.match(friendCodeFor("محمد", 0), /^CHILI\d{4}$/);
  for (let i = 0; i < CODE_TRIES; i++) assert.ok(friendCodeFor("Bartholomew", i).length <= MAX_CODE_LENGTH);
  const many = new Set(Array.from({ length: 50_000 }, () => friendCodeFor("Maya", 10)));
  // Random, so two in 50,000 can be the same (about 1 run in 2,000); making a code tries again when one is taken.
  assert.ok(many.size >= 49_997, `${many.size} different codes`);
  for (const c of many) assert.match(c, /^[B-Z]{5}\d{6}$/);
});

test("usernames lock, only an editor can change one; friend codes never repeat or change", { skip: !process.env.DATABASE_URL }, async () => {
  const tag = "z" + Math.random().toString(36).slice(2, 7).replace(/[^a-z]/g, "x");
  process.env.ADMIN_EMAILS = `boss-${tag}@example.com`;
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { peopleRouter } = await import("../server/src/routes/people.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/n", nativeRouter);
  app.use("/n", peopleRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/n`;
  type U = { id: string; email: string };
  const made: string[] = [];
  const make = async (n: string, data: object = {}) => {
    const u = await prisma.user.create({ data: { email: `${n}-${tag}@example.com`, displayName: `${tag} Person`, ...data } });
    made.push(u.id);
    return u;
  };
  const call = async (u: U, method: string, path: string, body?: object) => {
    const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}`, "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    return { status: r.status, body: (await r.json()) as any };
  };
  try {
    const [a, b, boss] = [await make("a"), await make("b"), await make("boss")];

    // Two people grabbing the same name at once: exactly one gets it.
    const both = await Promise.all([a, b].map((u) => call(u, "PATCH", "/me", { username: `${tag}one`, confirmUsername: true })));
    assert.deepEqual(both.map((r) => r.status).sort(), [200, 409]);
    const [win, lose] = both[0].status === 200 ? [a, b] : [b, a];
    const check = await call(lose, "GET", `/username/check?u=${tag.toUpperCase()}ONE`);
    assert.equal(check.body.ok, false);
    assert.match(check.body.error, /taken/);

    // One person confirming two names at once: one sticks.
    const two = await Promise.all(["two", "three"].map((x) => call(lose, "PATCH", "/me", { username: tag + x, confirmUsername: true })));
    assert.deepEqual(two.map((r) => r.status).sort(), [200, 409]);

    // Set: they can't change it, but they can ask.
    assert.equal((await call(win, "PATCH", "/me", { username: `${tag}new`, confirmUsername: true })).body.code, "usernameLocked");
    const theirs = (await prisma.user.findUniqueOrThrow({ where: { id: lose.id } })).username!;
    assert.equal((await call(win, "POST", "/me/username-request", { username: theirs })).body.code, "taken");
    assert.equal((await call(win, "POST", "/me/username-request", { username: `${tag}one` })).body.code, "same");
    assert.equal((await call(boss, "POST", "/me/username-request", { username: `${tag}x` })).body.code, "notLocked");
    assert.equal((await call(win, "GET", `/username/check?u=${tag}new`)).body.code, "usernameLocked");
    assert.equal((await call(win, "GET", `/username/check?u=${tag}new&ask=1`)).body.ok, true);
    assert.match((await call(win, "GET", `/username/check?u=${theirs}&ask=1`)).body.error, /taken/);
    const asks = await Promise.all([1, 2].map(() => call(win, "POST", "/me/username-request", { username: `${tag}new`, reason: "Married" })));
    assert.deepEqual(asks.map((r) => r.status), [200, 200]);
    assert.equal(await prisma.usernameRequest.count({ where: { userId: win.id } }), 1);

    // Only an editor sees and answers.
    assert.equal((await call(win, "GET", "/admin/username-requests")).status, 403);
    const list = (await call(boss, "GET", "/admin/username-requests")).body.requests.filter((r: any) => r.from === `${tag}one`);
    assert.equal(list.length, 1);
    assert.deepEqual([list[0].to, list[0].reason, list[0].free], [`${tag}new`, "Married", true]);
    assert.equal((await call(win, "POST", `/admin/username-requests/${list[0].id}/approve`)).status, 403);
    assert.equal((await call(boss, "POST", `/admin/username-requests/${list[0].id}/approve`, { username: "older" })).status, 409);
    assert.equal((await call(boss, "POST", `/admin/username-requests/${list[0].id}/approve`, { username: `${tag}new` })).status, 200);
    assert.equal((await call(boss, "POST", `/admin/username-requests/${list[0].id}/approve`)).status, 404);
    const after = await prisma.user.findUniqueOrThrow({ where: { id: win.id } });
    assert.equal(after.username, `${tag}new`);
    assert.ok(after.usernameLockedAt);
    assert.equal((await call(win, "GET", "/me/username-request")).body.request.status, "approved");
    // The old one stays held.
    assert.equal((await call(boss, "GET", `/username/check?u=${tag}one`)).body.ok, false);
    assert.equal((await call(boss, "PATCH", "/me", { username: `${tag}one`, confirmUsername: true })).status, 409);

    // No: they keep theirs.
    await call(win, "POST", "/me/username-request", { username: `${tag}other` });
    const no = (await call(boss, "GET", "/admin/username-requests")).body.requests.find((r: any) => r.to === `${tag}other`);
    assert.equal((await call(boss, "POST", `/admin/username-requests/${no.id}/decline`)).status, 200);
    assert.equal((await prisma.user.findUniqueOrThrow({ where: { id: win.id } })).username, `${tag}new`);

    // Friend codes: asked for twice at once it's one code; sending one is ignored; a rename doesn't change it.
    const codes = await Promise.all([1, 2, 3].map(() => call(win, "GET", "/me")));
    const code = (await prisma.user.findUniqueOrThrow({ where: { id: win.id } })).friendCode!;
    assert.deepEqual(new Set(codes.map((r) => r.body.user.inviteCode)), new Set([code]));
    await call(win, "PATCH", "/me", { friendCode: "BOSS0001", inviteCode: "BOSS0001", displayName: "Someone Else" });
    assert.equal((await prisma.user.findUniqueOrThrow({ where: { id: win.id } })).friendCode, code);
    // A placeholder becomes a real one on day one only.
    const day1 = await make("day1", { friendCode: `CHILI${String(Date.now()).slice(-6)}`, displayName: null });
    assert.match((await call(day1, "PATCH", "/me", { displayName: "Maya" })).body.user.inviteCode, /^MAYA\d{4,6}$/);
    const old = await make("old", { friendCode: `CHILI${String(Date.now() + 1).slice(-6)}`, displayName: null, createdAt: new Date(Date.now() - 48 * 3600_000) });
    assert.equal((await call(old, "PATCH", "/me", { displayName: "Maya" })).body.user.inviteCode, old.friendCode);

    // Every four-digit code of a name gone: the next person still gets one.
    await prisma.user.createMany({ data: Array.from({ length: 9000 }, (_, i) => ({ email: `full-${tag}-${i}@example.com`, friendCode: `${tag.toUpperCase()}${1000 + i}`.slice(0, 11) })), skipDuplicates: true });
    const late = await make("late");
    assert.match((await call(late, "GET", "/me")).body.user.inviteCode, new RegExp(`^${tag.toUpperCase()}\\d{5}$`));
  } finally {
    await prisma.user.deleteMany({ where: { OR: [{ id: { in: made } }, { email: { startsWith: `full-${tag}-` } }] } });
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.$disconnect();
  }
});
