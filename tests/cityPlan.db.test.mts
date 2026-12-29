import assert from "node:assert/strict";
import test from "node:test";
import { STAR_LIMIT, PLAN_LIMIT, buildPlan, tripCities } from "../server/src/lib/cityPlan.ts";
import { guideFor } from "../server/src/lib/guide.ts";

const crowd = (name: string, weight = 2, kind = "restaurant") => ({ name, kind, hint: { lat: 1, lng: 1 }, vote: { kind: "crowd" as const, line: "4.6 on Google from 900 people" }, weight });

test("votes for one place add up, and the strongest is the line shown", () => {
  const place = { key: "I1", name: "Casa Oliva", experience: "restaurant", lat: 1, lng: 1 };
  const plan = buildPlan([
    crowd("Casa Oliva"), crowd("Tasca Nova", 3.5),
    { name: "Casa Oliva", kind: "restaurant", place, vote: { kind: "friend", line: "Maya is obsessed with it" }, weight: 10 },
  ]);
  assert.deepEqual(plan.map((s) => s.name), ["Casa Oliva", "Tasca Nova"]);
  assert.equal(plan[0].votes[0].kind, "friend");
  assert.equal(plan[0].votes.length, 2);
  assert.equal(plan[0].place?.key, "I1");
});

test("a country becomes its best cities, and friends' favourites lift or add one", () => {
  const italy = tripCities("it", []).map((c) => c.name);
  assert.deepEqual([...italy.slice(0, 3)].sort(), ["Florence", "Milan", "Rome"]);
  assert.ok(tripCities("IT", []).every((c) => c.country === "IT" && c.lat > 35 && c.lat < 48 && c.lng > 6 && c.lng < 19));
  const at = (city: string) => ({ city, lat: 41, lng: 17 });
  const mine = tripCities("IT", [...Array.from({ length: 30 }, () => at("Bari")), at("Roma")]);
  assert.equal(mine[0].name, "Bari");
  assert.equal(mine.filter((c) => /^rom/i.test(c.name)).length, 1);
  assert.deepEqual(tripCities("AQ", []), []);
});

test("a week in Rome isn't a tasting menu every night: a star a day at most, and room for a trattoria", () => {
  const rome = guideFor("Rome").map((g) => ({ name: g.name, kind: g.kind, vote: { kind: "guide" as const, line: g.line, source: g.source }, weight: 4 + Math.min(3, g.weight) }));
  const isStar = (s: { votes: { line: string }[] }) => /MICHELIN stars?/.test(s.votes[0].line);
  const plan = buildPlan(rome).filter((s) => s.kind === "restaurant");
  assert.equal(plan.filter(isStar).length, STAR_LIMIT);
  assert.ok(plan.length - STAR_LIMIT >= 12, "enough everyday tables for two a day");
  const lisbon = guideFor("Lisbon").map((g) => ({ name: g.name, kind: g.kind, vote: { kind: "guide" as const, line: g.line, source: g.source }, weight: 7 }));
  assert.ok(buildPlan(lisbon).length > STAR_LIMIT, "where the lists have only stars, the rest still come, last");
  assert.ok(!guideFor("Turin").some((g) => g.name === "Unforgettable"), "a table that lost its star isn't sold as one");
});

test("nowhere you rated badly, whatever the outlet, and no more than the limit of a kind", () => {
  assert.deepEqual(buildPlan([crowd("Casa Oliva (Chiado)"), crowd("Bar Azul", 2, "bar")], ["Casa Oliva - Baixa"]).map((s) => s.name), ["Bar Azul"]);
  assert.equal(buildPlan(Array.from({ length: 60 }, (_, i) => crowd(`Café ${i}`, 2, "coffee"))).length, PLAN_LIMIT.coffee);
});

test("the guide over the real route: friends first, private visits never, two strangers never", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { recsRouter } = await import("../server/src/routes/recs.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use("/native", recsRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const tag = `plan-${Date.now()}`, city = `Testville ${Date.now()}`;
  const make = (n: string, shareVisits = true) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: n, shareVisits } });
  const [me, maya, s1, s2, s3, hidden] = [await make("Boss"), await make("Maya Khan"), await make("S1"), await make("S2"), await make("S3"), await make("Hidden", false)];
  const log = (u: { id: string }, name: string, verdict: number, over = {}) => prisma.visitEntry.create({
    data: { userId: u.id, customName: name, customCategory: "restaurant", applePlaceId: `${tag}-${name}`, city, country: "PT", lat: 38.7, lng: -9.1, verdict, visitDate: new Date(), ...over },
  });
  try {
    await prisma.friendship.create({ data: { requesterId: me.id, addresseeId: maya.id, status: "accepted" } });
    await log(maya, "Friend Place", 5);
    await log(maya, "Secret Place", 5, { justMe: true });
    for (const s of [s1, s2, s3]) await log(s, "Three Place", 4);
    for (const s of [s1, s2, hidden]) await log(s, "Two Place", 5);
    for (const s of [s1, s2, s3]) await log(s, "Bad Place", 5);
    await log(me, "Bad Place", 1);
    // The last verdict is the one that counts: Maya has gone off one, and won over by the other. So have you, on your own.
    const before = { visitDate: new Date(Date.now() - 90 * 86_400_000) };
    await log(maya, "Gone Off Place", 1);
    await log(maya, "Gone Off Place", 5, before);
    await log(maya, "Won Over Place", 5);
    await log(maya, "Won Over Place", 1, before);
    await log(me, "Won Over Place", 4);
    await log(me, "Won Over Place", 1, before);
    const get = async (qs: string) => {
      const r = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/native/trip/guide?${qs}`, { headers: { authorization: `Bearer ${signToken({ userId: me.id, email: me.email })}` } });
      return { status: r.status, body: (await r.json()) as { crowd: boolean; friendCount: number; dishes: unknown[]; spots: { name: string; dish?: string; votes: { line: string }[] }[] } };
    };
    const { status, body } = await get(new URLSearchParams({ city, country: "PT" }).toString());
    assert.equal(status, 200);
    assert.ok(!body.spots.some((x) => x.name === "Gone Off Place"), "a friend has gone off it since");
    assert.deepEqual(body.spots.map((s) => [s.name, s.votes[0].line]), [["Friend Place", "Maya is obsessed with it"], ["Won Over Place", "Maya is obsessed with it"], ["Three Place", "Loved by 3 people on Chili"]]);
    assert.equal(body.crowd, false);
    assert.equal(body.friendCount, 1);
    assert.equal((await get("")).status, 400);
    const cities = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/native/trip/cities?country=pt`, { headers: { authorization: `Bearer ${signToken({ userId: me.id, email: me.email })}` } }).then((r) => r.json()) as { cities: { name: string }[] };
    assert.ok(cities.cities.some((c) => c.name === "Lisbon") && cities.cities.some((c) => c.name === city));
    // What you love follows you: three good egg tarts at home make a friend's egg tart here the best vote of all.
    assert.deepEqual(body.dishes, []);
    for (let i = 0; i < 3; i++) await log(me, `Bakery ${i}`, 5, { city: "Elsewhere", country: "SG", answers: { dishes: JSON.stringify([{ name: "Portuguese egg tarts", qty: 2 }]) } });
    await log(maya, "Tart Place", 4, { answers: { dishes: JSON.stringify([{ name: "Pastéis de Nata", qty: 1 }]) } });
    await log(maya, "Hidden Tart", 5, { justMe: true, answers: { dishes: JSON.stringify([{ name: "Pastel de nata", qty: 1 }]) } });
    const { body: again } = await get(new URLSearchParams({ city, country: "PT" }).toString());
    assert.deepEqual(again.dishes, [{ dish: "pastel de nata", times: 3, loved: 3 }]);
    assert.deepEqual([again.spots[0].name, again.spots[0].votes[0].line, again.spots[0].dish], ["Tart Place", "Maya had the pastel de nata and loved it there", "pastel de nata"]);
    assert.ok(!again.spots.some((s) => s.name === "Hidden Tart"));
    const lisbon = await get(new URLSearchParams({ city: "Lisbon", country: "PT" }).toString());
    assert.ok(lisbon.body.spots.length >= 10, "Lisbon has the big lists");
  } finally {
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.$disconnect();
  }
});
