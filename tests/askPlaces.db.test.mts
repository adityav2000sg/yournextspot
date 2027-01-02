import assert from "node:assert/strict";
import test from "node:test";
import { ate, crowdQuery, isKind, priceFits, unproven, wantOf } from "../server/src/lib/askPlaces.ts";
import type { AskFilters } from "../server/src/lib/askChili.ts";

const none: AskFilters = { intent: "places", kind: "any", dishes: [], alsoCalled: [], cuisines: [], place: "", people: [], where: "", nearMe: false, from: "", to: "", month: 0, vibes: [], diets: [], party: 0, price: "any", verdict: "any", isNew: false, measure: "none", time: "", booking: "none", occasion: "", say: "" };
const visit = (over = {}) => ({ customName: "Place", customCuisine: null, note: null, favoriteItem: null, answers: null, ...over });

test("what was asked for is matched on whole words, in any spelling", () => {
  const pho = wantOf({ ...none, dishes: ["pho"], alsoCalled: ["phở"] })!;
  assert.ok(ate(visit({ answers: { dishes: [{ name: "Beef Phở", qty: 1 }] } }), pho));
  assert.ok(ate(visit({ favoriteItem: "two phos" }), pho));
  assert.ok(!ate(visit({ favoriteItem: "phone case" }), pho));
  assert.ok(!ate(visit({ note: "no pho left, sadly" }), pho), "a note proves nothing");
  assert.ok(isKind({ name: "Pho Bar" }, pho));
  assert.ok(isKind({ name: "Etna", cuisine: "Italian" }, wantOf({ ...none, cuisines: ["italian"] })!));
  assert.equal(wantOf(none), null);
});

test("the crowd is asked in plain words, and price and mood are never claimed", () => {
  assert.deepEqual(crowdQuery({ ...none, dishes: ["ramen"], diets: ["vegan"] }), { text: "best vegan ramen" });
  assert.deepEqual(crowdQuery({ ...none, occasion: "New Year's Eve dinner" }), { text: "best restaurant for New Year's Eve dinner", type: "restaurant" });
  assert.deepEqual(crowdQuery({ ...none, kind: "bar", vibes: ["quiet"] }), { text: "best quiet bar", type: "bar" });
  assert.equal(priceFits("PRICE_LEVEL_EXPENSIVE", "cheap"), false);
  assert.equal(priceFits(undefined, "cheap"), null);
  assert.deepEqual(unproven({ ...none, vibes: ["quiet"], diets: ["halal"], party: 8 }), ["halal", "quiet", "a table for 8"]);
});

test("places to go come from friends, three people or more, and the lists, and never give a private visit away", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { askRouter } = await import("../server/src/routes/ask.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/api/native", askRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const url = `http://127.0.0.1:${(server.address() as { port: number }).port}/api/native/ask/places`;
  const id = "ap" + Math.random().toString(36).slice(2, 9);
  const city = `Testville ${id}`;
  const names = ["Me", "Asha Rao", "Private Pat", "Sam", "Lee", "Kim"];
  const users = await Promise.all(names.map((displayName, n) => prisma.user.create({ data: { email: `${id}-${n}@example.com`, displayName, shareVisits: n !== 2 } })));
  const [me, asha, pat, sam, lee, kim] = users;
  const log = (u: { id: string }, name: string, over = {}) => prisma.visitEntry.create({ data: { userId: u.id, customName: name, customCategory: "restaurant" as const, city, lat: 10, lng: 10, verdict: 5, visitDate: new Date("2026-06-01"), ...over } });
  const ask = async (over: Partial<AskFilters>, body = {}, lang = "en") => {
    const r = await fetch(url, { method: "POST", headers: { authorization: `Bearer ${signToken({ userId: me.id, email: me.email })}`, "content-type": "application/json", "accept-language": lang }, body: JSON.stringify({ filters: { ...none, ...over }, city, ...body }) });
    return { status: r.status, ...((await r.json()) as { spots: { name: string; been: boolean; votes: { kind: string; line: string }[] }[]; unproven: string[]; crowd: boolean; nearby: { city: string; country: string } | null }) };
  };
  try {
    for (const f of [asha, pat]) await prisma.friendship.create({ data: { requesterId: me.id, addresseeId: f.id, status: "accepted" } });
    const ramen = { answers: { dishes: [{ name: "Shoyu ramen", qty: 1 }] } };
    await log(asha, "Noodle Room", ramen);
    await log(asha, "Steak Room", { answers: { dishes: [{ name: "Steak", qty: 1 }] } });
    await log(asha, "Secret Ramen", { justMe: true });
    await log(pat, "Pats Ramen", ramen);
    for (const u of [sam, lee]) await log(u, "Two People Ramen", ramen);
    for (const u of [sam, lee, kim]) await log(u, "Three People Ramen", ramen);
    await log(asha, "Bad Ramen", ramen); await log(me, "Bad Ramen", { verdict: 1 });
    await log(me, "Noodle Room", { verdict: 4 });

    const r = await ask({ dishes: ["ramen"], vibes: ["quiet"] });
    assert.deepEqual(r.spots.map((s) => s.name), ["Noodle Room", "Three People Ramen"]);
    assert.equal(r.spots[0].votes[0].line, "Asha had the ramen and loved it");
    assert.equal(r.spots[0].been, true);
    assert.equal(r.spots[1].votes[0].line, "Loved by 3 people on Chili");
    assert.deepEqual([r.unproven, r.crowd], [["quiet"], false]);
    assert.deepEqual((await ask({ dishes: ["ramen"], isNew: true })).spots.map((s) => s.name), ["Three People Ramen"]);
    assert.deepEqual((await ask({ dishes: ["tiramisu"] })).spots, []);
    assert.deepEqual((await ask({ dishes: ["ramen"], nearMe: true }, { city: "", lat: 10, lng: 10 })).spots.length, 2);
    assert.deepEqual((await ask({ dishes: ["ramen"], nearMe: true }, { city: "", lat: 11, lng: 11 })).spots, []);
    // "Where should I eat?": the best-loved bar still comes after everywhere to eat, unless they asked for a bar.
    for (const u of [asha, sam, lee, kim]) await log(u, "Loved Bar", { customCategory: "bar" as const });
    const eat = (await ask({})).spots.map((s) => s.name);
    assert.ok(eat.length > 1 && eat.at(-1) === "Loved Bar", eat.join());
    assert.deepEqual((await ask({ kind: "bar" })).spots.map((s) => s.name), ["Loved Bar"]);
    // Never the same place twice in one conversation, and nobody is sent to a counter for an occasion.
    assert.ok(!(await ask({}, { not: ["Noodle Room", "Loved Bar"] })).spots.some((s) => ["Noodle Room", "Loved Bar"].includes(s.name)));
    await log(asha, "Shawerma Corner");
    assert.ok((await ask({})).spots.some((s) => s.name === "Shawerma Corner"));
    for (const u of [asha, sam, lee, kim]) await log(u, "Loved Coffee", { customCategory: "coffee" as const });
    const eve = await ask({ occasion: "New Year's Eve dinner" }, { said: ["New Years dinner"], today: "2026-12-31" });
    assert.ok(eve.spots.length > 0 && !eve.spots.some((s) => ["Shawerma Corner", "Loved Coffee", "Loved Bar"].includes(s.name)), "a dinner is a restaurant");
    assert.deepEqual((await ask({ occasion: "New Year's Eve dinner" }, { said: ["Something else"], today: "2026-12-31", not: ["Noodle Room", "Steak Room", "Three People Ramen", "Two People Ramen"] })).spots, [], "and when they run out it's nothing, not a café");
    assert.deepEqual(eve.unproven, [], "nobody is told what can't be vouched for when nobody asked");
    assert.equal((await ask({ intent: "safety" })).status, 400);
    assert.equal((await ask({}, { city: "" })).status, 400);
    const tokyo = await ask({ kind: "bar" }, { city: "Tokyo", country: "JP" });
    assert.equal(tokyo.nearby, null);
    const pl = await ask({ dishes: ["ramen"], party: 8 }, {}, "pl-PL,pl;q=0.9");
    assert.deepEqual([pl.spots[0].votes[0].line, pl.spots[1].votes[0].line, pl.unproven], ["Asha poleca stąd: ramen", "Uwielbiane w Chili przez 3 osoby", ["stolik na 8"]]);
    // Nothing in a small town: the closest city that can answer the same question, and only if it can.
    const village = { city: `Village ${id}`, country: "IT", lat: 43.6, lng: 11.4 };
    const near = await ask({ kind: "restaurant" }, village);
    assert.deepEqual([near.spots, near.nearby], [[], { city: "Florence", country: "IT" }]);
    assert.equal((await ask({ kind: "restaurant" }, { ...near.nearby, lat: 43.77, lng: 11.25 })).spots.length, 6);
    assert.equal((await ask({ dishes: ["xiaolongbao of nowhere"] }, village)).nearby, null);
    assert.equal((await ask({ kind: "restaurant" }, { city: "Atlantis", lat: 0, lng: -30 })).nearby, null);
    assert.ok(tokyo.spots.length > 0 && tokyo.spots.every((s) => s.votes[0].kind === "guide"));
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: users.map((u) => u.id) } } });
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.$disconnect();
  }
});
