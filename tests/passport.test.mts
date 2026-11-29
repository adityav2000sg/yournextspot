import assert from "node:assert/strict";
import test from "node:test";
import { passportStats, type Stamp } from "../client/src/lib/passport.ts";
import { recommend } from "../client/src/lib/recommend.ts";
import { getSingaporeTimeContext } from "../client/src/lib/timeContext.ts";
import { staticSpots } from "../client/src/lib/staticCatalog.ts";
import { googlePlaces } from "../server/src/lib/googlePlaces.ts";

function stamp(i: number, cuisine: string, fields: Partial<Stamp> = {}): Stamp {
  return {
    id: String(i),
    spotId: null,
    rating: null,
    note: null,
    companion: null,
    favoriteItem: null,
    wouldReturn: null,
    visitDate: "2026-11-10",
    createdAt: "2026-11-10",
    updatedAt: "2026-11-10",
    spot: {
      name: "Table " + i,
      slug: "table-" + i,
      area: "Singapore",
      category: "restaurant",
      cuisine,
    },
    ...fields,
  };
}
test("37 of 100 unique restaurants remain Italian after revisits and drinks", () => {
  const visits = Array.from({ length: 100 }, (_, i) =>
    stamp(i, i < 37 ? "Italian" : "Japanese"),
  );
  const repeated = { ...visits[0], id: "repeat", visitDate: "2025-11-10" };
  const bar = {
    ...stamp(101, "Cocktail"),
    spot: {
      ...visits[0].spot,
      slug: null,
      googlePlaceId: "branchA",
      category: "bar" as const,
    },
  };
  const stats = passportStats([...visits, repeated, bar], "all", "all");
  assert.equal(stats.visits.length, 102);
  assert.equal(stats.places.length, 101);
  assert.equal(stats.denominator, 100);
  assert.equal(stats.cuisines.find((c) => c.label === "Italian")?.count, 37);
  assert.equal(stats.repeats[0].visits, 2);
  assert.equal(stats.average, null);
  assert.equal(
    passportStats([...visits, repeated, bar], "restaurant", "2025").visits
      .length,
    1,
  );
});
test("Google branches with the same nickname remain separate and repeated IDs merge", () => {
  const a = stamp(1, "Italian");
  const p = { ...a.spot, slug: null, googlePlaceId: "branchA" };
  const s = passportStats(
    [
      { ...a, spot: p },
      { ...a, spot: { ...p, name: "My favourite" } },
      { ...a, spot: { ...p, googlePlaceId: "branchB" } },
    ],
    "all",
    "all",
  );
  assert.equal(s.places.length, 2);
});
test("ranking respects category, budget, area, visited status and latest return preference", () => {
  const spot = staticSpots.find(
    (s) => s.price && s.area && s.category === "restaurant",
  )!;
  const visit = stamp(1, spot.cuisine ?? "", {
    spot,
    rating: 9,
    wouldReturn: true,
  });
  const time = getSingaporeTimeContext(new Date("2026-11-29T11:00:00Z"));
  const filters = { category: spot.category, area: spot.area! };
  const choices = recommend(
    staticSpots,
    filters,
    spot.price!.length,
    "discover",
    [visit],
    time,
  );
  assert.ok(
    choices.every(
      ({ spot: s }) =>
        s.slug !== spot.slug &&
        s.category === spot.category &&
        s.area === spot.area &&
        s.price &&
        s.price.length <= spot.price!.length,
    ),
  );
  assert.equal(
    recommend(staticSpots, filters, 0, "return", [visit], time)[0].spot.slug,
    spot.slug,
  );
  assert.equal(
    recommend(
      staticSpots,
      filters,
      0,
      "return",
      [visit, { ...visit, visitDate: "2026-11-28", wouldReturn: false }],
      time,
    ).length,
    0,
  );
  assert.equal(
    new Set(staticSpots.map((s) => s.slug)).size,
    staticSpots.length,
  );
});
test("Places transport handles missing keys, search restrictions and upstream quota", async () => {
  const oldKey = process.env.GOOGLE_PLACES_API_KEY;
  const original = globalThis.fetch;
  try {
    delete process.env.GOOGLE_PLACES_API_KEY;
    assert.equal(
      (await googlePlaces(new URLSearchParams({ q: "Dante NYC" }), "test"))
        .status,
      503,
    );
    process.env.GOOGLE_PLACES_API_KEY = "fixture";
    let sent: RequestInit | undefined;
    globalThis.fetch = async (_, init) => {
      sent = init;
      return Response.json({
        places: [
          { id: "branch", displayName: { text: "Dante" }, types: ["bar"] },
          { id: "other", types: ["school"] },
        ],
      });
    };
    const result = await googlePlaces(
      new URLSearchParams({ q: "Dante New York", open: "1" }),
      "test",
    );
    assert.equal((await result.json()).places.length, 1);
    assert.deepEqual(JSON.parse(sent!.body as string), {
      textQuery: "Dante New York",
      pageSize: 15,
      openNow: true,
    });
    globalThis.fetch = async () => new Response(null, { status: 429 });
    assert.equal(
      (await googlePlaces(new URLSearchParams({ q: "Dante" }), "test")).status,
      429,
    );
    assert.equal(
      (await googlePlaces(new URLSearchParams({ id: "bad/id" }), "test"))
        .status,
      400,
    );
  } finally {
    globalThis.fetch = original;
    if (oldKey) process.env.GOOGLE_PLACES_API_KEY = oldKey;
    else delete process.env.GOOGLE_PLACES_API_KEY;
  }
});
