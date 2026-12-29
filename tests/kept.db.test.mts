import assert from "node:assert/strict";
import test from "node:test";

test("goals, taste and guide choices are kept with the account, for its owner alone", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { keptRouter } = await import("../server/src/routes/kept.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json({ limit: "6mb" }));
  app.use("/me", keptRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/me/kept`;
  const tag = Math.random().toString(36).slice(2, 9);
  const [a, b] = await Promise.all(["a", "b"].map((n) => prisma.user.create({ data: { email: `kept-${n}-${tag}@example.com`, displayName: "Kept" } })));
  const call = async (u: typeof a | null, values?: object) => {
    const r = await fetch(base, { method: values ? "PUT" : "GET", headers: { ...(u ? { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}` } : {}), "content-type": "application/json" }, ...(values ? { body: JSON.stringify({ values }) } : {}) });
    return { status: r.status, body: (await r.json()) as any };
  };
  const mine = async (u: typeof a) => (await call(u)).body.values;
  try {
    assert.equal((await call(null)).status, 401);
    assert.equal((await call(null, { "goal.2027": "27" })).status, 401);
    assert.deepEqual(await mine(a), {});
    assert.equal((await call(a, { "goal.2027": "27", "guide.São Paulo": '{"intro":"Olá\\nyou"}' })).status, 200);
    assert.deepEqual(await mine(a), { "goal.2027": "27", "guide.São Paulo": '{"intro":"Olá\\nyou"}' });
    // Only what's named changes, and the same thing twice is fine.
    for (let i = 0; i < 2; i++) await call(a, { "goal.2027": "30" });
    assert.deepEqual(await mine(a), { "goal.2027": "30", "guide.São Paulo": '{"intro":"Olá\\nyou"}' });
    // Two phones at once: one of the two, whole.
    await Promise.all(["s:cheap", "s:fancy"].map((v) => call(a, { "taste.budget": v })));
    assert.ok(["s:cheap", "s:fancy"].includes((await mine(a))["taste.budget"]));
    // Someone else has none of it.
    assert.deepEqual(await mine(b), {});
    await call(b, { "goal.2027": "5" });
    assert.equal((await mine(a))["goal.2027"], "30");
    for (const bad of [{ goal: "1" }, { "Goal.1": "1" }, { "goal.a\nb": "1" }, { "goal.x": 5 }, { "goal.x": "a\0b" }, { "goal.x": "y".repeat(60_001) }]) assert.equal((await call(a, bad)).status, 400, JSON.stringify(bad).slice(0, 40));
    // No more than there's room for, but what's there can still change.
    for (let n = 0; n < 4; n++) await call(b, Object.fromEntries(Array.from({ length: 99 }, (_, i) => [`guide.c${n * 99 + i}`, "x"])));
    assert.equal((await call(b, Object.fromEntries(Array.from({ length: 9 }, (_, i) => [`guide.more${i}`, "x"])))).status, 409);
    assert.equal((await call(b, { "goal.2027": "6" })).status, 200);
    // The account goes, and all of it with it.
    await prisma.user.delete({ where: { id: b.id } });
    assert.equal(await prisma.keptValue.count({ where: { userId: b.id } }), 0);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [a.id, b.id] } } });
    server.close();
    await prisma.$disconnect();
  }
});
