import { test } from "node:test";
import assert from "node:assert/strict";
import { cityKey, guideFor, matchGuide } from "../server/src/lib/guide.ts";

test("a place on a list gets that list's line, plus how many more name it", () => {
  const v = matchGuide("Apartment Coffee", "coffee", "Singapore");
  assert.ok(v);
  assert.match(v.line, /^No\. 6 on the World's 100 Best Coffee Shops 2026, and \d more lists$/);
  assert.ok(v.lists >= 4);
});

test("Apple's longer or shorter names still match", () => {
  assert.ok(matchGuide("Chye Seng Huat Hardware Coffee Bar", "coffee", "Singapore"));
  assert.ok(matchGuide("Nylon Coffee", "coffee", "Singapore"));
  assert.ok(matchGuide("Meta Restaurant", "restaurant", "Singapore"));
  assert.ok(matchGuide("JAAN", "restaurant", "Singapore"));
  assert.ok(matchGuide("Jigger & Pony", "bar", "Singapore"));
  assert.equal(matchGuide("Jigger and Pony", "restaurant", "Singapore")?.source, "The World's 50 Best Bars 2026");
});

test("one-word names need the right kind and city", () => {
  assert.ok(matchGuide("Alchemist", "coffee", "Singapore"));
  assert.equal(matchGuide("Alchemist", "bar", "Singapore"), undefined);
  assert.equal(matchGuide("Alchemist", "coffee", "London"), undefined);
  assert.ok(matchGuide("Alchemist", "restaurant", "Copenhagen"));
  assert.equal(matchGuide("Dawn", "restaurant", "Singapore"), undefined);
  assert.ok(matchGuide("Native", "bar", "Singapore"));
  assert.equal(matchGuide("Native Kitchen", "restaurant", "Singapore"), undefined);
});

test("unrelated places and lookalikes don't match", () => {
  assert.equal(matchGuide("Three's A Crowd", "coffee", "Singapore"), undefined);
  assert.equal(matchGuide("Atlas", "bar", "Singapore")?.line, "A Chili pick");
  assert.equal(matchGuide("Atlas", "coffee", "Singapore"), undefined);
  assert.equal(matchGuide("The Coffee Bean & Tea Leaf", "coffee", "Singapore"), undefined);
  assert.equal(matchGuide("Coffee", "coffee", "Singapore"), undefined);
});

test("city names fold the way Apple gives them", () => {
  assert.equal(cityKey("New York City"), "new york");
  assert.equal(cityKey("Shibuya"), "tokyo");
  assert.ok(matchGuide("Bar Leone", "bar", "Central"));
});

test("the guide for a city is one row per place, strongest first", () => {
  const sg = guideFor("Singapore", "coffee");
  const names = sg.map((p) => p.name);
  assert.equal(new Set(names).size, names.length);
  assert.equal(names[0], "Apartment Coffee");
  assert.ok(sg.length > 50);
  assert.ok(guideFor("Singapore", "bar").some((p) => p.name === "Jigger & Pony"));
  assert.equal(guideFor("Nowhere").length, 0);
});

test("Chili's own picks vouch for Singapore spots the guides miss, and count once across kinds", () => {
  assert.equal(matchGuide("Dumpling Darlings", "restaurant", "Singapore")?.line, "A Chili pick");
  assert.equal(matchGuide("Atlas Coffeehouse", "coffee", "Singapore")?.lists, 2);
  assert.equal(matchGuide("Five Guys", "restaurant", "Singapore"), undefined);
  assert.equal(matchGuide("Jamie's Italian", "restaurant", "Singapore"), undefined);
  // A guide line beats "A Chili pick" when both name it.
  assert.match(matchGuide("Jigger & Pony", "bar", "Singapore")!.line, /World's 50 Best Bars 2026, and 2 more lists/);
});

test("the cities people fly to have everyday tables as well as stars", () => {
  for (const c of ["Istanbul", "Kyoto", "Osaka", "Bangkok", "Chiang Mai", "Phuket", "Hong Kong", "Dubai", "Penang", "Kuala Lumpur", "Prague", "Amsterdam", "Vienna", "Athens"]) {
    const all = guideFor(c), everyday = all.filter((g) => !/MICHELIN star/.test(g.line));
    assert.ok(all.length >= 10 && everyday.length >= 5, `${c}: ${all.length}, ${everyday.length} everyday`);
  }
  assert.equal(guideFor("Kadıköy").length, guideFor("Istanbul").length);
});
