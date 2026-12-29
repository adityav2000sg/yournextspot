import assert from "node:assert/strict";
import test from "node:test";
import { hadDish, lovedDishes } from "../server/src/lib/lovedDishes.ts";

const had = (verdict: number | null, ...dishes: string[]) => ({ verdict, answers: { dishes: JSON.stringify(dishes.map((name) => ({ name, qty: 1 }))) } });

test("tiramisu loved in Singapore counts in Italy, however it was typed, and not in Japan", () => {
  const visits = [had(5, "Tiramisu"), had(4, "Matcha Tiramisù"), had(5, "Burrata", "Classic tiramisus"), had(2, "tiramisu"), had(5, "Tonkotsu ramen"), had(5, "Ramen"), had(4, "Ramen")];
  assert.deepEqual(lovedDishes(visits, "it"), [{ dish: "tiramisu", times: 4, loved: 3 }]);
  assert.deepEqual(lovedDishes(visits, "JP").map((d) => d.dish), ["ramen"]);
  assert.deepEqual(lovedDishes(visits, "AQ"), []);
});

test("twice isn't a taste, a dish mostly shrugged at isn't a favourite, and a visit counts once", () => {
  assert.deepEqual(lovedDishes([had(5, "Pizza", "Pizza", "Pizza"), had(5, "Pizza")], "IT"), []);
  assert.deepEqual(lovedDishes([5, 5, 5, 2, 2, 3].map((v) => had(v, "Pizza")), "IT"), []);
  assert.deepEqual(lovedDishes([5, 5, null].map((v) => had(v, "Pizza")), "IT"), []);
});

test("whole words only, and the end of one dish never joins the next", () => {
  assert.ok(!hadDish(had(5, "Phone bill"), "pho", "VN"));
  assert.ok(!hadDish(had(5, "Mac", "Cheese"), "mac and cheese", "US"));
  assert.ok(hadDish(had(5, "Truffle Mac & Cheese"), "mac and cheese", "US"));
  assert.ok(hadDish({ verdict: 5, answers: { order: "Iced latte, crème brûlée" } }, "creme brulee", "FR"));
  assert.ok(hadDish({ verdict: 5, answers: null, favoriteItem: "Pho" }, "pho", "VN"));
});
