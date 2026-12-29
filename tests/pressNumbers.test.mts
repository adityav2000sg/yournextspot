import { test } from "node:test";
import assert from "node:assert/strict";
import { compact, pressTiles, weekGrowth } from "../server/src/lib/pressNumbers.ts";

test("compact rounds down", () => {
  assert.equal(compact(1234), "1,234");
  assert.equal(compact(12_480), "12.4k");
  assert.equal(compact(20_000), "20k");
  assert.equal(compact(1_259_000), "1.25M");
});

test("tiles hide numbers under their floor", () => {
  const small = { people: 40, visits: 300, cities: 4, countries: 2, friendships: 10, peopleWeekAgo: 20 };
  assert.deepEqual(pressTiles(small), []);
  const big = { people: 1500, visits: 9000, cities: 120, countries: 30, friendships: 800, peopleWeekAgo: 1000 };
  assert.equal(pressTiles(big).length, 5);
  assert.equal(pressTiles(big)[0].value, "1,500");
});

test("week growth only for real rises", () => {
  assert.equal(weekGrowth({ people: 1500, visits: 0, cities: 0, countries: 0, friendships: 0, peopleWeekAgo: 1000 }), "Up 50% in the last week");
  assert.equal(weekGrowth({ people: 1010, visits: 0, cities: 0, countries: 0, friendships: 0, peopleWeekAgo: 1000 }), null);
  assert.equal(weekGrowth({ people: 50, visits: 0, cities: 0, countries: 0, friendships: 0, peopleWeekAgo: 10 }), null);
});
