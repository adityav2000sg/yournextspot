import assert from "node:assert/strict";
import test from "node:test";
import { cleanFilters, filtersSchema, withoutBooking, askUserText } from "../server/src/lib/askChili.ts";

const base = { intent: "book", kind: "any", dishes: [], alsoCalled: [], cuisines: [], place: "Zuma", people: [], where: "", nearMe: false, from: "2026-12-30", to: "2026-12-30", month: 0, vibes: [], diets: [], party: 4, price: "any", verdict: "any", isNew: false, measure: "none" } as const;

test("a phone from before booking still gets something it can read, and its old filters are still accepted", () => {
  const old = filtersSchema.parse({ ...base, intent: "opinion" });
  assert.deepEqual([old.time, old.booking], ["", "none"]);
  const f = cleanFilters({ ...base, time: "19:00", booking: "new" }, "book Zuma for 4 tomorrow at 7")!;
  assert.deepEqual([f.intent, f.booking, f.time], ["book", "new", "19:00"]);
  assert.deepEqual([withoutBooking(f).intent, withoutBooking(f).place], ["opinion", "Zuma"]);
  assert.equal(withoutBooking({ ...f, place: "" }).intent, "places");
  // What the kind of booking is only counts for a booking, and a booking always has one.
  assert.equal(cleanFilters({ ...base, intent: "places", booking: "cancel" }, "Zuma")!.booking, "none");
  assert.equal(cleanFilters({ ...base, booking: "none" }, "Zuma")!.booking, "new");
  assert.equal(cleanFilters({ ...base, time: "25:00" }, "Zuma"), null);
  assert.match(askUserText("x", "2026-12-29"), /Wednesday 2026-12-30.*Tuesday 2027-01-05/);
});

test("one booking a month without Pro, kept with the account", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { askRouter } = await import("../server/src/routes/ask.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use(askRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const root = `http://127.0.0.1:${(server.address() as { port: number }).port}/ask/bookings`;
  const tag = Math.random().toString(36).slice(2, 9), month = new Date().toISOString().slice(0, 7);
  const [a, b, pro] = await Promise.all(["a", "b", "pro"].map((n) => prisma.user.create({ data: { email: `askbook-${n}-${tag}@example.com`, ...(n === "pro" ? { proUntil: new Date(Date.now() + 86_400_000) } : {}) } })));
  const call = async (u: typeof a | null, method: string, path = "", body?: object) => {
    const r = await fetch(root + path, { method, headers: { ...(u ? { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}` } : {}), "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    return { status: r.status, body: (await r.json()) as any };
  };
  const [one, two] = [crypto.randomUUID(), crypto.randomUUID()];
  const use = async (u: typeof a, key: string) => (await call(u, "POST", "", { key, month })).body.ok;
  try {
    assert.equal((await call(null, "POST", "", { key: one, month })).status, 401);
    assert.equal((await call(null, "GET", `?month=${month}`)).status, 401);
    assert.equal((await call(a, "GET", `?month=${month}`)).body.key, null);
    // The same request again is still the same one. Another is one too many.
    for (const [key, ok] of [[one, true], [one, true], [two, false], [one, true]] as const) assert.equal(await use(a, key), ok);
    assert.equal((await call(a, "GET", `?month=${month}`)).body.key, one);
    // Nobody else's.
    await call(b, "DELETE", `/${one}`);
    assert.equal(await use(a, two), false);
    // They were full: it's theirs again.
    await call(a, "DELETE", `/${one}`);
    assert.equal(await use(a, two), true);
    // Two phones at the same moment: exactly one of them.
    const both = await Promise.all(Array.from({ length: 8 }, () => use(b, crypto.randomUUID())));
    assert.equal(both.filter(Boolean).length, 1);
    // Pro has as many as they like, and none of them is counted.
    for (let i = 0; i < 4; i++) assert.equal(await use(pro, crypto.randomUUID()), true);
    assert.equal(await prisma.askBooking.count({ where: { userId: pro.id } }), 0);
    // Another month can't be made up to get more.
    for (const m of ["2020-01", "2099-12", "2026-13", ""]) assert.equal((await call(a, "POST", "", { key: one, month: m })).status, 400, m);
    assert.equal((await call(a, "POST", "", { key: "no", month })).status, 400);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [a.id, b.id, pro.id] } } });
    assert.equal(await prisma.askBooking.count({ where: { userId: a.id } }), 0);
    server.close();
    await prisma.$disconnect();
  }
});
