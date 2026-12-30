import assert from "node:assert/strict";
import test from "node:test";
import { areaQueries, buildProfile, crowdLine, isChain, isProven, junkType, looksWeight, qualityScore, ratingBand, surpriseOrder, tasteFit, twinOf, type Tag } from "../server/src/lib/recsEngine.ts";

const tag = (key: string, o: Partial<Tag> = {}): Tag => ({
  key, name: key, city: "Singapore", setting: "standalone", priceTier: 2, vibes: [], cuisine: "", crowd: "mixed", chain: false,
  reputation: 1, blurb: "", aesthetic: 1, signature: "", bestFor: [], version: 2, ...o,
});

// Someone who loves good-looking cafés and modern Japanese, and hated a food-court chicken rice.
const dawn = tag("Dawn", { cuisine: "Specialty coffee", vibes: ["aesthetic", "design-led", "cosy"], aesthetic: 3, priceTier: 2, reputation: 2 });
const bakerCook = tag("Baker & Cook", { cuisine: "Bakery", vibes: ["aesthetic", "cosy"], aesthetic: 2, reputation: 2 });
const omakase = tag("Hashida", { cuisine: "Japanese", vibes: ["upscale", "date-night"], priceTier: 4, aesthetic: 2, reputation: 3 });
const kopitiam = tag("Food Court Chicken Rice", { cuisine: "Hawker", setting: "food_court", vibes: ["casual", "quick-bite"], priceTier: 1, aesthetic: 0 });
const profile = buildProfile([
  { tag: dawn, verdict: 5 }, { tag: bakerCook, verdict: 4 }, { tag: omakase, verdict: 5 }, { tag: kopitiam, verdict: 1 },
]);

test("the profile learns what you love and what you avoid from your whole log", () => {
  assert.ok((profile.vibe.get("aesthetic") ?? 0) > 0.5);
  assert.ok((profile.cuisine.get("japanese") ?? 0) > 0.3);
  assert.ok((profile.cuisine.get("hawker") ?? 0) < 0);
  assert.ok((profile.setting.get("food_court") ?? 0) < 0);
  assert.ok(profile.price > 2.4, `price ${profile.price}`);
  assert.ok(profile.looks >= 2);
  assert.equal(profile.loved.length, 3);
});

test("a design-led café beats a plain one, and a mall chain falls far behind", () => {
  const prettyCafe = tag("Apartment Coffee", { cuisine: "Specialty coffee", vibes: ["aesthetic", "design-led"], aesthetic: 3 });
  const plainCafe = tag("Corner Cafe", { cuisine: "Cafe", vibes: ["casual"], aesthetic: 0, priceTier: 1 });
  const hawker = tag("Some Stall", { cuisine: "Hawker", setting: "hawker", vibes: ["casual", "quick-bite"], priceTier: 1, aesthetic: 0 });
  const fit = (t: Tag) => tasteFit(t, profile) + t.aesthetic * looksWeight(profile);
  assert.ok(fit(prettyCafe) > fit(plainCafe) + 3, `${fit(prettyCafe)} vs ${fit(plainCafe)}`);
  assert.ok(fit(plainCafe) > fit(hawker));
});

test("Because you loved: names the loved place it's most like", () => {
  const t = tag("Glyph Supply", { cuisine: "Specialty coffee", vibes: ["aesthetic", "design-led"], aesthetic: 3 });
  const twin = twinOf(t, profile);
  assert.equal(twin?.name, "Dawn");
  assert.deepEqual(twin?.shared, ["aesthetic", "design led"]);
  assert.equal(twinOf(tag("Random Pub", { cuisine: "Pub", vibes: ["lively"] }), profile), null);
});

test("ratings are trusted by how many gave them; poorly rated places never pass", () => {
  assert.equal(ratingBand(4.8, 2400), "great");
  assert.equal(ratingBand(4.4, 900), "good");
  assert.equal(ratingBand(3.9, 600), "bad");
  assert.equal(ratingBand(4.1, 300), "bad");     // average at best
  assert.equal(ratingBand(5, 6), "thin");        // six reviews say nothing
  assert.equal(ratingBand(3.2, 6), "bad");
  assert.equal(ratingBand(undefined, undefined), "none");
  // 4.6 from 2,000 people beats 4.9 from 20.
  assert.ok(qualityScore({ rating: 4.6, count: 2000 }) > qualityScore({ rating: 4.9, count: 20 }));
});

test("only places with some evidence they're good count as proven", () => {
  assert.equal(isProven({ band: "none", reputation: 0, aesthetic: 1 }), false);
  assert.equal(isProven({ band: "thin", reputation: 1, aesthetic: 1 }), false);
  assert.equal(isProven({ band: "good" }), true);
  assert.equal(isProven({ band: "none", reputation: 2 }), true);
  assert.equal(isProven({ band: "none", buzz: true }), true);
});

test("fast food and food courts are junk to Google too", () => {
  assert.ok(junkType("fast_food_restaurant"));
  assert.ok(junkType("food_court"));
  assert.ok(!junkType("japanese_restaurant"));
  assert.ok(!junkType(undefined));
});

test("area searches follow what the pick is for and what you love", () => {
  assert.deepEqual(areaQueries("restaurant", "", profile).map((q) => q.text), ["best japanese restaurant", "aesthetic restaurant"]);
  assert.equal(areaQueries("coffee", "", profile)[1].text, "aesthetic cafe");
  assert.equal(areaQueries("", "", profile, 8)[0].type, "cafe");
  assert.equal(areaQueries("", "", profile, 22)[0].type, "bar");
  const newbie = buildProfile([]);
  assert.equal(areaQueries("restaurant", "", newbie)[0].text, "best restaurants");
});

test("with no logs, what you told us stands in", () => {
  const p = buildProfile([], { budget: "treat", looks: "aesthetic" });
  assert.equal(p.places, 0);
  assert.ok(p.price > 3);
  assert.equal(looksWeight(p, "aesthetic"), 1.4);
});

test("chains never need recommending, matched on the brand wherever the outlet is", async () => {
  const { brandKey } = await import("../server/src/lib/placeMatch.ts");
  assert.equal(isChain(brandKey("Starbucks Reserve - Orchard")), true);
  assert.equal(isChain(brandKey("McDonald's (Soho)")), true);
  assert.equal(isChain(brandKey("Pret A Manger @ Paddington")), true);
  assert.equal(isChain(brandKey("Five Guys | Covent Garden")), true);
  assert.equal(isChain(brandKey("Odette")), false);
  assert.equal(isChain(brandKey("Leon's Bistro")), false);
});

test("the crowd is a vote only when lots of people rate it highly", () => {
  assert.equal(crowdLine(4.7, 2300), "4.7 on Google from 2,300 people");
  assert.equal(crowdLine(4.8, 90), null);
  assert.equal(crowdLine(4.3, 5000), null);
  assert.equal(crowdLine(undefined, undefined), null);
});

test("Surprise me: a friend's favourite leads one time in five, and only then", () => {
  const best = ["friend 1", "friend 2", "find 1", "friend 3", "find 2"], friends = (x: string) => x.startsWith("friend");
  assert.deepEqual(surpriseOrder(best, friends, 0.5), ["find 1", "find 2", "friend 1", "friend 2", "friend 3"]);
  assert.equal(surpriseOrder(best, friends, 0.1)[0], "friend 1");
  assert.equal(surpriseOrder(["friend 1"], friends, 0.9)[0], "friend 1");
  assert.equal(surpriseOrder(["find 1"], friends, 0)[0], "find 1");
});
