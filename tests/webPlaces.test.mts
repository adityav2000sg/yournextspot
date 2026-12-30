import test from "node:test";
import assert from "node:assert/strict";
import { cityAndCountry, fromApple, fromGoogle, kindFromApple, kindFromGoogle, nearFrom } from "../server/src/lib/webPlaces.ts";
import { typeFromThree, validPicks, askPreview } from "../server/src/lib/webType.ts";

test("Apple's suggestions keep places and leave out its 'Search Nearby' rows", () => {
  const got = fromApple({ results: [
    { completionUrl: "/v1/search?q=Nearby", displayLines: ["coffee", "Search Nearby"] },
    { completionUrl: "/v1/search?q=Saddle&metadata=abc", displayLines: ["Saddle Cafe", "Al Wasl Rd, Dubai, United Arab Emirates"], location: { lat: 25.2, lng: 55.25 }, structuredAddress: { locality: "Dubai" } },
    { completionUrl: "https://elsewhere.example/x", displayLines: ["Odd One"], location: { lat: 1, lng: 2 } },
  ] });
  assert.equal(got.length, 2);
  assert.deepEqual(got[0], { name: "Saddle Cafe", where: "Al Wasl Rd, Dubai, United Arab Emirates", city: "Dubai", country: "United Arab Emirates", lat: 25.2, lng: 55.25, ref: "/v1/search?q=Saddle&metadata=abc" });
  assert.equal(got[1].ref, undefined, "only Apple's own search paths are followed");
  assert.deepEqual(fromApple(null), []);
  assert.deepEqual(fromApple({ results: "no" }), []);
});

test("Google's suggestions put places to eat and drink first and drop nothing", () => {
  const row = (name: string, where: string, types: string[]) => ({ placePrediction: { types, structuredFormat: { mainText: { text: name }, secondaryText: { text: where } } } });
  const got = fromGoogle({ suggestions: [
    row("Atlas Tower", "Singapore", ["point_of_interest"]),
    row("Atlas", "North Bridge Road, Singapore", ["bar", "point_of_interest"]),
    row("Tiong Bahru Bakery", "Eng Hoon Street, Singapore", ["bakery", "cafe"]),
    { queryPrediction: { text: { text: "atlas bar" } } },
  ] });
  assert.deepEqual(got.map((p) => p.name), ["Atlas", "Tiong Bahru Bakery", "Atlas Tower"]);
  assert.equal(got[0].kind, "bar");
  assert.equal(got[1].kind, "coffee");
  assert.equal(got[0].country, "Singapore");
  assert.equal(got[0].city, "Singapore");
});

test("the city is read from Google's address line, however it is punctuated", () => {
  const city = (w: string) => cityAndCountry(w);
  assert.deepEqual(city("Al Wasl Road - Dubai - United Arab Emirates"), { city: "Dubai", country: "United Arab Emirates" });
  assert.deepEqual(city("Sharjah - United Arab Emirates"), { city: "Sharjah", country: "United Arab Emirates" });
  assert.deepEqual(city("North Bridge Road, Singapore"), { city: "Singapore", country: "Singapore" });
  assert.deepEqual(city("East Houston Street, New York, NY, USA"), { city: "New York", country: "USA" });
  assert.deepEqual(city("Neustiftgasse, Vienna, Austria"), { city: "Vienna", country: "Austria" });
  assert.deepEqual(city("Crown Street, Surry Hills NSW, Australia"), { city: "Surry Hills", country: "Australia" });
  assert.deepEqual(city("Via Cesare Sersale, Naples, Metropolitan City of Naples, Italy").country, "Italy");
  assert.deepEqual(city("Japan"), { city: "Japan", country: "Japan" });
  assert.deepEqual(city(""), { city: "", country: "" });
});

test("the kind comes from the map's own category", () => {
  assert.equal(kindFromApple("Cafe"), "coffee");
  assert.equal(kindFromApple("Nightlife"), "bar");
  assert.equal(kindFromApple("Restaurant"), "restaurant");
  assert.equal(kindFromApple(undefined), "restaurant");
  assert.equal(kindFromGoogle(["italian_restaurant", "food"]), "restaurant");
  assert.equal(kindFromGoogle(["cocktail_bar"]), "bar");
  assert.equal(kindFromGoogle("x"), "restaurant");
});

test("search leans to the place already picked, else the time zone's city", () => {
  assert.deepEqual(nearFrom("25.2,55.27", "Asia/Singapore"), [25.2, 55.27]);
  assert.deepEqual(nearFrom("", "Asia/Dubai"), [25.2, 55.27]);
  assert.equal(nearFrom("999,5", "Nowhere/Land"), null);
  assert.equal(nearFrom("1,2;drop", "constructor"), null);
});

test("places in three countries make a globetrotter, and one country changes nothing", () => {
  const p = (why: string, country: string) => ({ kind: "restaurant", why, country });
  assert.equal(typeFromThree(validPicks([p("food", "Italy"), p("food", "Japan"), p("room", "Peru")])!), "globetrotter");
  assert.equal(typeFromThree(validPicks([p("food", "Italy"), p("food", "italy "), p("room", "Italy")])!), "connoisseur");
  assert.equal(typeFromThree(validPicks([p("food", "Italy"), p("food", "Japan"), p("food", "Italy")])!), "connoisseur", "two countries only lean");
  assert.equal(validPicks([{ kind: "bar", why: "late", country: 7 }, p("food", ""), p("food", "x")])!.length, 3);
});

test("the page's own link has a picture", () => {
  const png = askPreview()!;
  assert.equal(png.readUInt32BE(16), 800);
  assert.ok(png.length < 300_000);
});
