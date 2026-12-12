import assert from "node:assert/strict";
import test from "node:test";
import { buzzLine, feedsFor, matchBuzz, parseFeed, rollUp, servesWhat, trustedRating, wordLines, worthReading, type Mention } from "../server/src/lib/buzz.ts";
import { brandKey } from "../server/src/lib/placeMatch.ts";

const rss = `<?xml version="1.0"?><rss><channel><title>Eatbook</title>
<item><title><![CDATA[10 New Cafés In November 2026 &#8211; Pistachio Croissants &amp; More]]></title>
<link>https://eatbook.sg/new-cafes-nov-2026/</link>
<description><![CDATA[<p>From a <b>sunlit</b> bakery in Tiong Bahru to&hellip;</p>]]></description>
<pubDate>Mon, 30 Nov 2026 04:00:00 +0000</pubDate></item>
<item><title>Easy Laksa Recipe</title><link>https://eatbook.sg/laksa-recipe/</link><pubDate>Mon, 30 Nov 2026 04:00:00 +0000</pubDate></item>
</channel></rss>`;

const atom = `<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>The hottest new restaurants in NYC</title>
<link rel="alternate" type="text/html" href="https://ny.eater.com/maps/hottest"/><published>2026-12-01T10:00:00-05:00</published>
<summary type="html">&lt;p&gt;Where to eat now&lt;/p&gt;</summary></entry></feed>`;

test("RSS items come out clean: entities, CDATA and HTML stripped", () => {
  const items = parseFeed(rss);
  assert.equal(items.length, 2);
  assert.equal(items[0].title, "10 New Cafés In November 2026 – Pistachio Croissants & More");
  assert.equal(items[0].url, "https://eatbook.sg/new-cafes-nov-2026/");
  assert.equal(items[0].summary, "From a sunlit bakery in Tiong Bahru to…");
  assert.equal(items[0].published?.toISOString(), "2026-11-30T04:00:00.000Z");
});

test("Atom entries work too", () => {
  const [e] = parseFeed(atom);
  assert.equal(e.url, "https://ny.eater.com/maps/hottest");
  assert.equal(e.summary, "Where to eat now");
});

test("recipes and old posts aren't read", () => {
  const now = new Date("2026-12-07T00:00:00Z");
  const [cafes, recipe] = parseFeed(rss);
  assert.equal(worthReading(cafes, now), true);
  assert.equal(worthReading(recipe, now), false);
  assert.equal(worthReading({ ...cafes, published: new Date("2026-08-01") }, now), false);
});

test("cities find their feeds, Apple's other spellings included", () => {
  assert.equal(feedsFor("singapore")?.city, "Singapore");
  assert.equal(feedsFor("Bangalore")?.city, "Bengaluru");
  assert.equal(feedsFor("Brooklyn")?.city, "New York");
  assert.equal(feedsFor("Ipoh"), null);
});

const m = (name: string, source: string, url: string, days: number, extra: Partial<Mention> = {}): Mention => ({
  nameKey: name.toLowerCase(), name, area: "", kind: "coffee", why: "", signature: "", aesthetic: false,
  source, url, title: "t", publishedAt: new Date(Date.parse("2026-12-07T00:00:00Z") - days * 86_400_000), ...extra,
});

test("more sources and fresher write-ups rank higher", () => {
  const now = new Date("2026-12-07T00:00:00Z");
  const places = rollUp([
    m("Old Favourite", "Eatbook", "a1", 100), m("Old Favourite", "Eatbook", "a2", 110),
    m("New Bakery", "Eatbook", "b1", 3, { signature: "Pistachio croissant", aesthetic: true }), m("New Bakery", "Seth Lui", "b2", 5),
  ], now);
  assert.equal(places[0].name, "New Bakery");
  assert.equal(places[0].sources, 2);
  assert.equal(places[0].signature, "Pistachio croissant");
  assert.equal(places[0].aesthetic, true);
  assert.equal(buzzLine(places[0], now), "Eatbook and 1 more wrote it up this week. Get the pistachio croissant");
});

test("buzz matches a venue by name, branch suffixes allowed, generic words not enough", () => {
  const buzz = [{ nameKey: "tiong bahru bakery" }, { nameKey: "the coffee bar" }];
  assert.ok(matchBuzz("Tiong Bahru Bakery", buzz));
  assert.ok(matchBuzz("Tiong Bahru Bakery Galicier", buzz));
  assert.equal(matchBuzz("Coffee Bar Republic", buzz), undefined);
  assert.equal(matchBuzz("Bakery", buzz), undefined);
});

test("a 4.9 from a dozen people is trusted less than a 4.6 from thousands", () => {
  assert.ok(trustedRating(4.6, 3000) > trustedRating(4.9, 12));
  assert.equal(trustedRating(0, 0), 4.2);
});

test("Google's facts keep a dumpling house out of a coffee pick", () => {
  assert.equal(servesWhat("restaurant", "coffee", { servesCoffee: false }), false);
  assert.equal(servesWhat("coffee", "", { servesCoffee: true }), true);
  assert.equal(servesWhat("coffee", "", {}), true);   // unknown is fine
  assert.equal(servesWhat("bar", "", { servesBeer: false, servesWine: false, servesCocktails: false }), false);
  assert.equal(servesWhat("restaurant", "breakfast", { servesBreakfast: false, servesBrunch: true }), true);
});

test("outlets of the same place share a brand", () => {
  const k = brandKey("Dumpling Darlings");
  assert.equal(brandKey("Dumpling Darlings (Amoy Street)"), k);
  assert.equal(brandKey("Dumpling Darlings @ Outram"), k);
  assert.equal(brandKey("The Dumpling Darlings - Tanjong Pagar"), k);
  assert.notEqual(brandKey("Dumpling Darlings Express"), k);
  assert.equal(brandKey("Wine-RVLT"), "wine rvlt");
});

test("the four lines of what people are saying", () => {
  const w = wordLines("**Loved for:** The pork and chive dumplings.\nOrder: Spicy chilli oil dumplings\n- Heads-up: Queues at lunch\nVibe: Small, buzzy, casual");
  assert.deepEqual(w, { found: true, love: "The pork and chive dumplings.", order: "Spicy chilli oil dumplings", headsUp: "Queues at lunch", vibe: "Small, buzzy, casual" });
  assert.equal(wordLines("NOT FOUND").found, false);
});

test("cafés in the day, bars from 5 pm, restaurants any time", async () => {
  const { suitsHour } = await import("../server/src/lib/buzz.ts");
  assert.equal(suitsHour("coffee", 9), true);
  assert.equal(suitsHour("coffee", 20), false);
  assert.equal(suitsHour("bar", 9), false);
  assert.equal(suitsHour("bar", 18), true);
  assert.equal(suitsHour("bar", 1), true);
  assert.equal(suitsHour("restaurant", 3), true);
});

test("venuesIn finds known venues in a title or summary without AI", async () => {
  const { venuesIn } = await import("../server/src/lib/buzz.ts");
  const known = [
    { name: "Atlas", kind: "bar" }, { name: "Burnt Ends", kind: "restaurant" }, { name: "The Coconut Club", kind: "restaurant" },
    { name: "Native", kind: "bar" }, { name: "Cure", kind: "restaurant" }, { name: "Odette", kind: "restaurant" },
  ];
  const names = (title: string, summary: string) => venuesIn({ title, summary }, known).map((v) => v.name).sort();
  assert.deepEqual(names("Burnt Ends Reopens With A New Menu", "The barbecue spot is back."), ["Burnt Ends"]);
  assert.deepEqual(names("Coconut Club Opens Second Outlet", "Nasi lemak fans rejoice."), ["The Coconut Club"]);
  // Everyday words only count mid-sentence in a sentence-case line.
  assert.deepEqual(names("10 Best Native Singaporean Dishes You Must Try", "A local food guide."), []);
  assert.deepEqual(names("New openings", "Native ingredients shine here. A cure for the Monday blues."), []);
  assert.deepEqual(names("Where to drink", "This week Native is pouring foraged cocktails."), ["Native"]);
  // Unusual names count anywhere, but only with their capital.
  assert.deepEqual(names("Odette Named Asia's Best", "Odette tops the list again, ahead of Atlas."), ["Atlas", "Odette"]);
  assert.deepEqual(names("an atlas of noodles", "maps and more"), []);
});

test("venuesIn finds a long official name by its one real word", async () => {
  const { venuesIn } = await import("../server/src/lib/buzz.ts");
  const known = [{ name: "Populus Cafe", kind: "coffee" }, { name: "Homeground Coffee Roasters", kind: "coffee" }, { name: "Dusk Restaurant & Bar", kind: "bar" }];
  const names = (title: string, summary: string) => venuesIn({ title, summary }, known).map((v) => v.name).sort();
  assert.deepEqual(names("The Populus – Long-Standing Brunch Favourite", "The Populus has been around since 2015."), ["Populus Cafe"]);
  assert.deepEqual(names("Where To Watch The Sunset", "Head out at dusk for the view."), []);
});
