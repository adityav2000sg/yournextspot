import assert from "node:assert/strict";
import test from "node:test";
import {
  bestPlaces, cityBreakdown, distinctPlaces, favouritePlaces, latestPerSpot, stillLoved, monthKey, monthWindow, placeKey, profileStats, safeTimeZone,
  thisMonthPlaces, visitPlace, type Said, type StatVisit,
} from "../server/src/lib/friendStats.ts";

let n = 0;
// Spots count one brand per city (like the app), so each Apple place gets its own name unless a test sets one.
const v = (o: Partial<StatVisit & Said>): StatVisit & Said => ({
  createdAt: new Date("2026-11-10T12:00:00Z"), moment: "Dinner", answers: {},
  id: `v${n++}`, applePlaceId: null, googlePlaceId: null, customName: o.applePlaceId ? `Place ${o.applePlaceId}` : "Somewhere", customCategory: "restaurant", customCuisine: null,
  customArea: null, city: "Singapore", country: "SG", lat: null, lng: null, verdict: 4, visitDate: new Date("2026-11-10T12:00:00Z"), ...o,
});

test("a place is its Apple ID, or its name in its city", () => {
  assert.equal(placeKey(v({ applePlaceId: "I1", customName: "Burnt Ends" })), placeKey(v({ applePlaceId: "I1", customName: "Burnt Ends (new)" })));
  assert.equal(placeKey(v({ customName: "Candlenut " })), placeKey(v({ customName: "candlenut" })));
  assert.notEqual(placeKey(v({ customName: "Candlenut", city: "Singapore" })), placeKey(v({ customName: "Candlenut", city: "London" })));
  const visits = [v({ applePlaceId: "I1" }), v({ applePlaceId: "I1" }), v({ customName: "Dishoom", city: "London" }), v({ customName: "Dishoom", city: "London" }), v({ customName: "Dishoom", city: "Mumbai" })];
  assert.equal(distinctPlaces(visits), 3);
});

test("this month counts distinct places in the viewer's zone", () => {
  const now = new Date("2026-12-07T10:00:00Z");
  const visits = [
    v({ applePlaceId: "A", visitDate: new Date("2026-12-01T09:00:00Z") }),
    v({ applePlaceId: "A", visitDate: new Date("2026-12-03T09:00:00Z") }),   // same place again
    v({ applePlaceId: "B", visitDate: new Date("2026-12-06T20:00:00Z") }),
    v({ applePlaceId: "C", visitDate: new Date("2026-11-30T20:00:00Z") }),   // 1 Dec 04:00 in Singapore
    v({ applePlaceId: "D", visitDate: new Date("2026-10-30T20:00:00Z") }),
  ];
  assert.equal(thisMonthPlaces(visits, now, "UTC"), 2);
  assert.equal(thisMonthPlaces(visits, now, "Asia/Singapore"), 3);
  // Early on 1 Dec UTC it's still November in Los Angeles.
  assert.equal(monthKey(new Date("2026-12-01T03:00:00Z"), "America/Los_Angeles"), "2026-11");
  assert.equal(monthKey(new Date("2026-12-01T03:00:00Z"), "UTC"), "2026-12");
  const w = monthWindow(now);
  assert.ok(w.gte.getTime() < Date.UTC(2026, 10, 30, 10) && w.lte.getTime() > Date.UTC(2027, 0, 1, 14), "window covers the month in every zone");
});

test("unknown zones fall back to UTC", () => {
  assert.equal(safeTimeZone("Asia/Singapore"), "Asia/Singapore");
  assert.equal(safeTimeZone("Nowhere/Special"), "UTC");
  assert.equal(safeTimeZone(undefined), "UTC");
  assert.equal(safeTimeZone(["Asia/Singapore"]), "UTC");
});

test("cities are busiest first, by distinct places, with their country", () => {
  const visits = [
    v({ applePlaceId: "S1" }), v({ applePlaceId: "S1" }), v({ applePlaceId: "S2" }), v({ applePlaceId: "S3", city: "singapore " }),
    v({ applePlaceId: "L1", city: "London", country: "GB" }), v({ applePlaceId: "L1", city: "London", country: "GB" }),
    v({ applePlaceId: "B1", city: "Bangkok", country: null }), v({ applePlaceId: "B2", city: "Bangkok", country: "TH" }),
    v({ applePlaceId: "X", city: null }), v({ applePlaceId: "Y", city: "  " }),
  ];
  assert.deepEqual(cityBreakdown(visits), [
    { name: "Singapore", country: "SG", spots: 3 },
    { name: "Bangkok", country: "TH", spots: 2 },
    { name: "London", country: "GB", spots: 1 },
  ]);
});

test("favourites are places rated 5, most visited first, at most 12", () => {
  const visits = [
    v({ applePlaceId: "once", verdict: 5, visitDate: new Date("2026-11-20T12:00:00Z") }),
    v({ applePlaceId: "thrice", verdict: 4, visitDate: new Date("2026-09-01T12:00:00Z") }),
    v({ applePlaceId: "thrice", verdict: 5, visitDate: new Date("2026-10-01T12:00:00Z") }),
    v({ applePlaceId: "thrice", verdict: 4, customName: "Latest name", visitDate: new Date("2026-11-01T12:00:00Z") }),
    v({ applePlaceId: "meh", verdict: 3 }), v({ applePlaceId: "meh", verdict: 3 }), v({ applePlaceId: "meh", verdict: 3 }), v({ applePlaceId: "meh", verdict: 3 }),
  ];
  const favs = favouritePlaces(visits);
  assert.deepEqual(favs.map((f) => f.applePlaceId), ["thrice", "once"]);
  assert.equal(favs[0].customName, "Latest name", "each favourite is shown from its latest visit");
  const many = Array.from({ length: 20 }, (_, i) => v({ applePlaceId: `p${i}`, verdict: 5 }));
  assert.equal(favouritePlaces(many).length, 12);
  assert.equal(favouritePlaces(many, 3).length, 3);
});

test("profile numbers: spots, visits, cities, this month and since", () => {
  const now = new Date("2026-12-07T10:00:00Z");
  const visits = [
    v({ applePlaceId: "A", visitDate: new Date("2026-12-02T12:00:00Z") }),
    v({ applePlaceId: "A", visitDate: new Date("2025-03-04T08:00:00Z") }),
    v({ applePlaceId: "B", city: "London", visitDate: new Date("2026-06-01T12:00:00Z") }),
  ];
  assert.deepEqual(profileStats(visits, now, "UTC"), { spots: 2, visits: 3, cities: 2, thisMonthSpots: 1, since: "2025-03-04T08:00:00.000Z" });
  assert.deepEqual(profileStats([], now, "UTC"), { spots: 0, visits: 0, cities: 0, thisMonthSpots: 0, since: null });
});

test("a place is shaped the way the app reads it in the feed", () => {
  const p = visitPlace(v({ id: "v9", applePlaceId: null, googlePlaceId: "G1", customName: "Kopi", customCategory: "coffee", customArea: "Tiong Bahru", lat: 1.28, lng: 103.83 }));
  assert.deepEqual(p, { key: "G1", name: "Kopi", experience: "coffee", cuisine: null, area: "Tiong Bahru", city: "Singapore", country: "SG", lat: 1.28, lng: 103.83, applePlaceId: null });
});

test("best places: by the latest verdict, Obsessed first, then most visited, never anything under Would go back", () => {
  const visits = [
    v({ applePlaceId: "MEH", verdict: 3 }),
    v({ applePlaceId: "GOOD", verdict: 4 }), v({ applePlaceId: "GOOD", verdict: 4 }), v({ applePlaceId: "GOOD", verdict: 4 }),
    v({ applePlaceId: "GONE", verdict: 5, visitDate: new Date("2026-10-01T12:00:00Z") }),
    v({ applePlaceId: "GONE", verdict: 1, visitDate: new Date("2026-12-01T12:00:00Z") }),   // gone off it since
    v({ applePlaceId: "LOVE", verdict: 2, visitDate: new Date("2026-10-01T12:00:00Z") }),
    v({ applePlaceId: "LOVE", verdict: 5, visitDate: new Date("2026-12-01T12:00:00Z") }),   // won over since
    v({ applePlaceId: "ONCE", verdict: 4 }),
  ];
  for (const vs of [visits, [...visits].reverse()]) {
    const best = bestPlaces(vs, 10);
    assert.deepEqual(best.map((b) => b.visit.applePlaceId), ["LOVE", "GOOD", "ONCE"]);
    assert.equal(best[0].best, 5);
    assert.equal(best[0].visit.visitDate.toISOString(), "2026-12-01T12:00:00.000Z");
    assert.equal(best[1].visits, 3);
  }
  assert.equal(bestPlaces(visits, 2).length, 2);
});

test("a spot someone has gone off stops being one they love, for them alone", () => {
  const row = (userId: string, name: string, verdict: number) => ({ ...v({ customName: name, verdict }), userId });
  // The one logged last comes first here. Two outlets of one brand are one spot.
  const rows = [row("ana", "Kiln (Soho)", 1), row("ben", "Kiln", 5), row("ana", "Kiln", 5), row("ana", "Atlas", 4), row("ana", "Atlas", 2)];
  rows.forEach((r, i) => { r.createdAt = new Date(Date.UTC(2026, 10, 10, 12, 60 - i)); });
  assert.deepEqual(stillLoved([...rows].reverse()).map((r) => `${r.userId} ${r.customName}`), ["ben Kiln", "ana Atlas"]);
  assert.deepEqual(latestPerSpot(rows).map((r) => `${r.userId} ${r.customName} ${r.verdict}`), ["ana Kiln (Soho) 1", "ben Kiln 5", "ana Atlas 4"]);
});

test("the later of two visits on a day is the later meal, then the one logged last, as in the app", () => {
  const at = (day: string, moment: string | null, verdict: number, hour: number, logged = 0, customCategory = "restaurant") =>
    v({ customName: "Kiln", customCategory, moment, verdict, visitDate: new Date(Date.UTC(2026, 5, 1, hour)), createdAt: new Date(Date.UTC(2026, 5, 2, 0, logged)), answers: { _day: day } });
  const says = (...vs: ReturnType<typeof at>[]) => { for (const x of [vs, [...vs].reverse()]) assert.equal(latestPerSpot(x)[0].verdict, 5); };
  says(at("2026-06-01", "Dinner", 5, 9, 0), at("2026-06-01", "Lunch", 1, 13, 5));      // dinner, written down first
  says(at("2026-06-01", "Dinner", 5, 9, 5), at("2026-06-01", "Dinner", 1, 9, 0));      // same meal: logged last
  says(at("2026-06-01", "Lunch", 5, 9), at("2026-06-01", null, 1, 13));                 // no meal comes first
  says(at("2026-06-02", "Breakfast", 5, 0), at("2026-06-01", "Late night", 1, 15));     // the day where they were, not in London
  says(at("2026-06-01", "Evening", 5, 9, 0, "bar"), at("2026-06-01", "Midday", 1, 13, 5, "bar"));
});
