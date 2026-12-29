import { test } from "node:test";
import assert from "node:assert/strict";
import { guideFor, matchGuide, takeTurns } from "../server/src/lib/guide.js";
import { GUIDE_LISTS } from "../server/src/data/guides.js";
import { normName } from "../server/src/lib/placeMatch.js";
import { guideBooks } from "../server/src/lib/guideProgress.js";

test("Dubai knows where its own people go", () => {
  const names = guideFor("Dubai").map((p) => p.name);
  for (const n of ["Saddle", "مخمخة"]) assert.ok(names.some((x) => x.includes(n)), n);
  assert.ok(matchGuide("Saddle Cafe", "coffee", "Dubai"));
  assert.ok(matchGuide("Makhmakha Cafe", "coffee", "Dubai"));
  assert.ok(matchGuide("شاي مخمخة", "coffee", "Dubai"), "what Apple Maps calls it");
});

test("a big city offers restaurants, cafés and bars, by locals and by critics", () => {
  for (const city of ["Dubai", "London", "Paris", "New York", "Tokyo", "Hong Kong", "Bangkok", "Rome", "Mexico City", "Istanbul", "Mumbai", "Sydney", "Melbourne", "Dublin", "Berlin", "Lisbon"]) {
    const first = guideFor(city).slice(0, 40);
    for (const kind of ["restaurant", "coffee", "bar"]) assert.ok(first.some((p) => p.kind === kind), `${city} ${kind}`);
    assert.ok(first.filter((p) => p.everyday).length >= 8, `${city} everyday ${first.filter((p) => p.everyday).length}`);
    // India and Australia have no MICHELIN Guide, so few of their places are on an awards list.
    assert.ok(first.filter((p) => !p.everyday).length >= (["Mumbai", "Sydney", "Melbourne"].includes(city) ? 1 : 5), `${city} acclaimed ${first.filter((p) => !p.everyday).length}`);
  }
});

test("each place comes once, with a vote and a link behind it", () => {
  for (const city of ["Dubai", "London", "Canggu", "Seoul"]) {
    const all = guideFor(city);
    assert.equal(new Set(all.map((p) => p.name + p.kind)).size, all.length, city);
    assert.ok(all.every((p) => p.line && p.source && p.url.startsWith("https://")));
  }
});

test("a place two lists spell differently still comes once", () => {
  const naples = guideFor("Naples").map((p) => p.name);
  assert.equal(naples.filter((n) => /Starita/.test(n)).length, 1);
  assert.equal(naples.filter((n) => /Mexico/.test(n)).length, 1);
});

test("the thin cities have places of their own, whatever Apple calls the town", () => {
  for (const city of ["Naples", "Riyadh", "Doha", "Seoul", "Cairo", "Nairobi", "Lima", "Hanoi"]) assert.ok(guideFor(city).length >= 25, city);
  assert.ok(matchGuide("NOK by Alara", "restaurant", "Eti-Osa"));
  assert.ok(matchGuide("Liguria", "bar", "Providencia"));
});

test("more stars come before fewer, and a higher rank before a lower one", () => {
  const paris = guideFor("Paris", "restaurant").filter((p) => /MICHELIN star/.test(p.line) && p.weight === 3).map((p) => p.line.split(" ")[0]);
  assert.ok(paris.lastIndexOf("Three") < paris.indexOf("One"));
});

test("local favourites vouch for a place but aren't a list to tick off", () => {
  const local = GUIDE_LISTS.filter((l) => l.local);
  assert.ok(local.length > 100);
  const books = JSON.stringify(guideBooks([]));
  assert.ok(!books.includes("local-"));
});

test("takeTurns alternates and drops nothing", () => {
  assert.deepEqual(takeTurns([1, 3, 5, 2], (n) => n % 2 === 0), [1, 2, 3, 5]);
});

test("names in other alphabets are names too", () => {
  assert.notEqual(normName("شاي مخمخة"), normName("قهوة سادل"));
  assert.equal(normName("  شاي  مخمخة "), "شاي مخمخة");
  assert.equal(normName("Café Ñandú & Co"), "cafe nandu and co");
  assert.equal(normName("!!!"), "");
});
