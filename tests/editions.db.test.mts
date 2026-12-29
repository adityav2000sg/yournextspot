import assert from "node:assert/strict";
import test from "node:test";

test("editors give First Edition by friend code; nobody else can", { skip: !process.env.DATABASE_URL }, async () => {
  const tag = "e" + Math.random().toString(36).slice(2, 8);
  process.env.ADMIN_EMAILS = `boss-${tag}@example.com`;
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { editionsRouter } = await import("../server/src/routes/editions.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { refreshPro } = await import("../server/src/lib/pro.ts");
  const { default: express } = await import("express");
  const app = express().use(express.json()).use("/n", nativeRouter).use("/n", editionsRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/n`;
  const make = (n: string, data: object = {}) => prisma.user.create({ data: { email: `${n}-${tag}@example.com`, displayName: n, ...data } });
  const call = async (u: { id: string; email: string }, method: string, path: string, body?: object) => {
    const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}`, "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    return { status: r.status, body: (await r.json()) as any };
  };
  const [boss, a, b] = [await make("boss"), await make("a", { friendCode: `A${tag}`.toUpperCase() }), await make("b", { username: tag, inviteCode: `I${tag}` })];
  try {
    for (const [m, p] of [["GET", ""], ["POST", "/find"], ["POST", `/${a.id}`], ["DELETE", `/${a.id}`]]) assert.equal((await call(a, m, `/admin/editions${p}`)).status, 403);
    assert.equal((await call(boss, "POST", "/admin/editions/find", { who: "nobody-here" })).status, 404);
    const found = await call(boss, "POST", "/admin/editions/find", { who: ` a${tag} ` });
    assert.equal(found.body.person.id, a.id);
    assert.equal(found.body.person.has, false);
    assert.equal((await call(boss, "POST", "/admin/editions/find", { who: `@${tag}` })).body.person.id, b.id);

    assert.equal((await call(a, "GET", "/me")).body.user.edition, null);
    assert.equal((await call(a, "GET", "/me")).body.user.gift, false);
    const [x, y] = await Promise.all([call(boss, "POST", `/admin/editions/${a.id}`), call(boss, "POST", `/admin/editions/${b.id}`)]);
    assert.deepEqual([x.body.person.has, y.body.person.has, (await call(boss, "POST", `/admin/editions/${a.id}`)).body.person.has], [true, true, true]);
    const mine = (await call(a, "GET", "/me")).body.user;
    assert.equal(mine.edition, "First Edition");   // never a number
    assert.equal(mine.founder, false);   // 1.3.5 would show the old red card
    assert.equal(mine.pro, true);
    // Still to be opened, on any phone, until one of them says it has been. Changing something else doesn't open it.
    assert.equal(mine.gift, true);
    assert.equal((await call(a, "PATCH", "/me", { homeCity: "Dubai" })).body.user.gift, true);
    assert.equal((await call(a, "PATCH", "/me", { giftSeen: true })).body.user.gift, false);
    assert.equal((await call(a, "GET", "/me")).body.user.gift, false);
    assert.equal((await call(boss, "GET", "/admin/editions")).body.people.filter((p: any) => [a.id, b.id].includes(p.id)).length, 2);

    // A subscription ending never ends the gift; taking the gift back never ends a subscription.
    await refreshPro(a.id);
    assert.equal((await call(a, "GET", "/me")).body.user.pro, true);
    await prisma.proSubscription.create({ data: { originalId: tag, userId: b.id, productId: "x.monthly", expiresAt: new Date(Date.now() + 864e5), signedAt: new Date(), trial: false, sandbox: true } });
    for (const u of [a, b]) assert.equal((await call(boss, "DELETE", `/admin/editions/${u.id}`)).status, 200);
    const [a2, b2] = [(await call(a, "GET", "/me")).body.user, (await call(b, "GET", "/me")).body.user];
    assert.deepEqual([a2.edition, a2.pro, b2.edition, b2.pro], [null, false, null, true]);
    // Pro they pay for is no gift, and one given again is a new one to open.
    assert.equal(b2.gift, false);
    await call(boss, "POST", `/admin/editions/${a.id}`);
    assert.equal((await call(a, "GET", "/me")).body.user.gift, true);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [boss.id, a.id, b.id] } } });
    server.close();
    await prisma.$disconnect();
  }
});
