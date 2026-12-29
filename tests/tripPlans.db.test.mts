import assert from "node:assert/strict";
import test from "node:test";

test("trips are kept with the account: the latest change wins, a deleted one stays deleted, nobody else sees them", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { tripsRouter } = await import("../server/src/routes/trips.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json({ limit: "6mb" }));
  app.use("/me", tripsRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/me`;
  const tag = Math.random().toString(36).slice(2, 9);
  const [a, b] = await Promise.all(["a", "b"].map((n) => prisma.user.create({ data: { email: `plan-${n}-${tag}@example.com`, displayName: "Trip" } })));
  const call = async (u: typeof a | null, method: string, path: string, body?: object) => {
    const r = await fetch(base + path, { method, headers: { ...(u ? { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}` } : {}), "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    return { status: r.status, body: (await r.json()) as any };
  };
  const at = (m: number) => new Date(Date.UTC(2026, 11, 1, 12, m)).toISOString();
  const id = "0F8E1A2B-1111-4222-8333-444455556666";
  const mine = async (u: typeof a) => (await call(u, "GET", "/trips")).body.trips as { id: string; trip: any; changedAt: string }[];
  try {
    assert.equal((await call(null, "GET", "/trips")).status, 401);
    assert.equal((await call(a, "PUT", `/trips/${id}`, { changedAt: at(5), trip: { country: "IT", days: [1, 2] } })).status, 200);
    assert.deepEqual((await mine(a)).map((t) => [t.id, t.trip.country, t.changedAt]), [[id, "IT", at(5)]]);
    // An older change arriving late changes nothing; a newer one does; the same one again is fine.
    await call(a, "PUT", `/trips/${id}`, { changedAt: at(3), trip: { country: "OLD" } });
    assert.equal((await mine(a))[0].trip.country, "IT");
    for (let i = 0; i < 2; i++) await call(a, "PUT", `/trips/${id}`, { changedAt: at(8), trip: { country: "IT", cancelled: at(8) } });
    assert.equal((await mine(a))[0].trip.cancelled, at(8));
    // Someone else has none, and the same id is theirs alone.
    assert.deepEqual(await mine(b), []);
    await call(b, "PUT", `/trips/${id}`, { changedAt: at(9), trip: { country: "JP" } });
    assert.equal((await mine(a))[0].trip.country, "IT");
    // Deleted: the id stays, empty, and an older change doesn't bring it back.
    assert.equal((await call(a, "DELETE", `/trips/${id}?changedAt=${at(10)}`)).status, 200);
    await call(a, "PUT", `/trips/${id}`, { changedAt: at(9), trip: { country: "IT" } });
    assert.deepEqual((await mine(a)).map((t) => [t.id, t.trip]), [[id, null]]);
    assert.equal((await mine(b))[0].trip.country, "JP");
    // Two phones at once: the later one is kept, whichever arrives first.
    const two = "AAAAAAAA-1111-4222-8333-444455556666";
    await Promise.all([20, 22, 21, 19].map((m) => call(a, "PUT", `/trips/${two}`, { changedAt: at(m), trip: { m } })));
    assert.equal((await mine(a)).find((t) => t.id === two)!.trip.m, 22);
    // A phone set to 2030 counts as now.
    await call(a, "PUT", `/trips/${two}`, { changedAt: "2030-01-01T00:00:00Z", trip: { m: 1 } });
    assert.ok(new Date((await mine(a)).find((t) => t.id === two)!.changedAt) <= new Date());
    assert.equal((await call(a, "PUT", "/trips/x", { changedAt: at(1), trip: {} })).status, 400);
    assert.equal((await call(a, "PUT", `/trips/${id}`, { trip: {} })).status, 400);
    assert.equal((await call(a, "PUT", `/trips/${id}`, { changedAt: at(1), trip: { x: "y".repeat(200_001) } })).status, 413);
    // The account goes, and its trips with it.
    await prisma.user.delete({ where: { id: b.id } });
    assert.equal(await prisma.tripPlan.count({ where: { userId: b.id } }), 0);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [a.id, b.id] } } });
    server.close();
    await prisma.$disconnect();
  }
});
