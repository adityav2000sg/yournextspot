import assert from "node:assert/strict";
import test from "node:test";
import { PlaceIndex, normName } from "../server/src/lib/placeMatch.ts";

const burnt = { key: "I1", name: "Burnt Ends", experience: "restaurant", lat: 1.3051, lng: 103.8162 };

test("the same Apple place lines up across people", () => {
  const idx = new PlaceIndex<string>();
  idx.add(burnt, "me");
  idx.add({ ...burnt, name: "Burnt Ends Bar" }, "priya");
  assert.equal(idx.groups.length, 1);
  assert.deepEqual(idx.groups[0].items, ["me", "priya"]);
});

test("an older save without Apple's ID matches by name within 200 m", () => {
  const idx = new PlaceIndex<string>();
  idx.add(burnt, "me");
  idx.add({ key: "Burnt Ends", name: "burnt ends", experience: "restaurant", lat: 1.3055, lng: 103.8165 }, "priya");
  assert.equal(idx.groups.length, 1);
});

test("a chain's other outlet across town stays separate", () => {
  const idx = new PlaceIndex<string>();
  idx.add({ key: "A", name: "Baker & Cook", experience: "coffee", lat: 1.3260, lng: 103.8070 }, "me");
  idx.add({ key: "B", name: "Baker and Cook", experience: "coffee", lat: 1.2790, lng: 103.8410 }, "priya");
  assert.equal(idx.groups.length, 2);
});

test("names compare without accents, case or symbols", () => {
  assert.equal(normName("Café Kitsuné & Co."), "cafe kitsune and co");
});
