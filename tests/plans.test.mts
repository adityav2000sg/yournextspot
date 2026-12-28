import assert from "node:assert/strict";
import test from "node:test";
import { isA, tableFit, tableOf, tableQuery } from "../server/src/lib/plans.ts";

const v = (o: Partial<{ diet: string[]; up: string[]; skip: string[]; budget: number }>) => ({ diet: [], up: [], skip: [], budget: 0, ...o });

test("a table is everyone at once: every diet, the lowest budget, most wanted first, a skip beats an up for", () => {
  const t = tableOf([v({ up: ["Thai", "Italian"], budget: 3 }), v({ up: ["italian"], diet: ["halal"], budget: 2 }), v({ up: ["Thai"], skip: ["Seafood"] }), v({ up: ["Italian", "Indian"], skip: ["thai"] })]);
  assert.deepEqual(t, { diet: ["halal"], up: ["Italian", "Indian"], skip: ["Seafood", "thai"], budget: 2 });
  assert.equal(tableOf([v({}), v({})]).budget, 0);
  assert.equal(tableOf([v({ budget: 3 })], 1).budget, 1);
  assert.deepEqual(tableOf([v({ up: ["Thai", "thai"] }), v({ up: ["Indian"] }), v({ up: ["Indian"] })]).up, ["Indian", "Thai"]);
});

test("cuisines match what's on the sign, whole words only", () => {
  assert.ok(isA("Japanese", "", "Kinoya Ramen"));
  assert.ok(isA("Burgers", "", "High Joint Burgers"));
  assert.ok(isA("Middle Eastern", "Lebanese", "Al Falamanki"));
  assert.ok(isA("Thai", "Thai", "Fusion Ceviche") && !isA("Thai", "", "Thaikon"));
  assert.ok(!isA("Beer", "", "The Public Kitchen"));
  assert.ok(!isA("Steak", "Indian", "Trèsind"));
});

test("a no from anyone at the table rules a place out; an unknown price doesn't", () => {
  const p = { kind: "restaurant", cuisine: "Thai", name: "Long Teng" };
  const t = v({ up: ["Thai"], budget: 2 });
  assert.equal(tableFit(v({ skip: ["Thai"] }), p, 0), -Infinity);
  assert.equal(tableFit(t, { ...p, googlePrice: "PRICE_LEVEL_EXPENSIVE" }, 0), -Infinity);
  assert.equal(tableFit(t, { ...p, price: 3 }, 0), -Infinity);
  assert.equal(tableFit(t, p, 0), 3);
  assert.equal(tableFit(t, p, -2), -Infinity);
  assert.ok(tableFit(t, { ...p, cuisine: "Indian" }, 0) < tableFit(t, p, 0));
});

test("the area search asks for what the table wants, with nothing odd in it", () => {
  assert.deepEqual(tableQuery("Thai", ""), { text: "best Thai restaurant", type: "restaurant" });
  assert.deepEqual(tableQuery("Wine", "bar"), { text: "best Wine bar", type: "bar" });
  assert.equal(tableQuery("<>", ""), null);
});
