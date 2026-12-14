import assert from "node:assert/strict";
import test from "node:test";
import { dietFit } from "../server/src/routes/recs.ts";
import { hotPlaces } from "../server/src/routes/discover.ts";
import { digestLine, isDigestHour } from "../server/src/lib/digest.ts";

test("dietary profile nudges picks without hiding them", () => {
  assert.ok(dietFit(["no-alcohol"], "bar", "cocktails", "Atlas") < 0);
  assert.equal(dietFit(["no-alcohol"], "restaurant", "italian", "Luce"), 0);
  assert.ok(dietFit(["vegan"], "restaurant", "vegan", "Plant Lab") > 1);
  assert.ok(dietFit(["vegetarian"], "restaurant", "steakhouse", "Bistecca") < 0);
  assert.ok(dietFit(["halal"], "restaurant", "", "Founder Bak Kut Teh") < 0);
  assert.ok(dietFit(["halal"], "restaurant", "malay", "Hjh Maimunah") > 0);
  assert.equal(dietFit([], "bar", "", "Atlas"), 0);
});

test("hot right now needs three different people and ranks by people", () => {
  const v = (userId: string, name: string, applePlaceId: string | null = null) => ({ userId, customName: name, city: "Lisbon", applePlaceId });
  const rows = [
    v("a", "Taberna"), v("b", "taberna "), v("c", "Taberna"), v("a", "Taberna"),
    v("a", "Cafe X", "I1"), v("b", "Cafe X", "I1"), v("c", "Cafe X", "I1"), v("d", "Cafe X", "I1"),
    v("a", "Solo"), v("b", "Solo"),
  ];
  const hot = hotPlaces(rows);
  assert.deepEqual(hot.map((h) => [h.key, h.people.size]), [["I1", 4], ["name:taberna|lisbon", 3]]);
});

test("Sunday digest only for a real week, at 6pm local", () => {
  assert.equal(digestLine(["Maya"], 5), null);
  assert.equal(digestLine(["Maya Tan", "Raj"], 1), null);
  assert.equal(digestLine(["Maya Tan", "Raj"], 4)?.title, "2 friends tried new spots this week");
  assert.match(digestLine(["Maya Tan", "Raj", "Li"], 4)!.body, /^Maya and 2 others found 4 new places/);
  // Sunday 13 Dec 2026, 18:30 in Singapore is 10:30 UTC.
  assert.equal(isDigestHour("Asia/Singapore", new Date("2026-12-13T10:30:00Z")), true);
  assert.equal(isDigestHour("Asia/Singapore", new Date("2026-12-13T11:30:00Z")), false);
  assert.equal(isDigestHour("Europe/London", new Date("2026-12-13T18:10:00Z")), true);
});
