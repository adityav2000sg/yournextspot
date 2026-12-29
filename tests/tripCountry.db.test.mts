import assert from "node:assert/strict";
import test from "node:test";

test("the free trip's country is kept from the first time, and only for the person who made it", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/n", nativeRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/n`;
  const tag = Math.random().toString(36).slice(2, 9);
  const made = await Promise.all(["a", "b"].map((n) => prisma.user.create({ data: { email: `trip-${n}-${tag}@example.com`, displayName: "Trip" } })));
  const call = async (u: { id: string; email: string } | null, method: string, path: string, body?: object) => {
    const r = await fetch(base + path, { method, headers: { ...(u ? { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}` } : {}), "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    return { status: r.status, body: (await r.json()) as any };
  };
  try {
    const [a, b] = made;
    const mine = async (u: typeof a) => (await call(u, "GET", "/me")).body.user.tripCountry;
    assert.equal(await mine(a), null);
    assert.equal((await call(a, "POST", "/me/trip-country", { country: "it" })).body.tripCountry, "IT");
    // Said again, or another one: the first stays.
    assert.equal((await call(a, "POST", "/me/trip-country", { country: "JP" })).body.tripCountry, "IT");
    assert.equal(await mine(a), "IT");
    assert.equal(await mine(b), null);
    for (const bad of [{}, { country: "Italy" }, { country: 3 }]) assert.equal((await call(b, "POST", "/me/trip-country", bad)).status, 400);
    assert.equal((await call(null, "POST", "/me/trip-country", { country: "IT" })).status, 401);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: made.map((u) => u.id) } } });
    server.close();
    await prisma.$disconnect();
  }
});
