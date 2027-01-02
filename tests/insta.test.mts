import { test } from "node:test";
import assert from "node:assert/strict";
import { instaLines } from "../server/src/lib/insta.ts";
import { parseDishes, visitDishes } from "../server/src/lib/dishes.ts";

test("venue lines come out as names with a reason, whatever the formatting", () => {
  const text = `Here are some spots creators love:
1. **Nylon Coffee Roasters** | single-origin pour-overs in Everton Park
- Apartment Coffee — minimalist room, light roasts
* Tiong Hoe Specialty Coffee: neighbourhood roaster
Kurasu
Nylon Coffee Roasters | again
Sources: instagram.com`;
  assert.deepEqual(instaLines(text).map((p) => p.name), ["Nylon Coffee Roasters", "Apartment Coffee", "Tiong Hoe Specialty Coffee", "Kurasu"]);
  assert.equal(instaLines(text)[0].why, "single-origin pour-overs in Everton Park");
});

test("sentences aren't names", () => {
  assert.deepEqual(instaLines("I couldn't find recent Instagram posts about cafés in this area that are still open."), []);
});

test("dishes: one row each with a count; old typed orders come back as written", () => {
  assert.deepEqual(parseDishes('[{"name":"Iced latte","qty":1},{"name":"Chorizo, eggs and avo","qty":2}]'),
    [{ name: "Iced latte", qty: 1 }, { name: "Chorizo, eggs and avo", qty: 2 }]);
  assert.deepEqual(parseDishes([{ name: "  Negroni ", qty: 0 }, { name: "" }, "Fries"]), [{ name: "Negroni", qty: 1 }, { name: "Fries", qty: 1 }]);
  assert.deepEqual(parseDishes([{ name: "Burrata", qty: 1, star: true }, { name: "Fries", star: false }]), [{ name: "Burrata", qty: 1, star: true }, { name: "Fries", qty: 1 }]);
  assert.deepEqual(parseDishes("not json"), []);
  assert.deepEqual(visitDishes({ order: "Iced latte, chorizo, eggs and avo" }), { dishes: [], ordered: "Iced latte, chorizo, eggs and avo" });
  assert.deepEqual(visitDishes({ dishes: '[{"name":"Flat white","qty":1}]', order: "Flat white" }), { dishes: [{ name: "Flat white", qty: 1 }] });
  assert.deepEqual(visitDishes({}), { dishes: [] });
});
