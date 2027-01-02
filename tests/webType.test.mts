import assert from "node:assert/strict";
import test from "node:test";
import { TYPES } from "../server/src/lib/archetype.ts";
import { typeFromThree, typePreview, validPicks, webTypeKeys, WEB_KINDS, WEB_WHYS, type WebPick } from "../server/src/lib/webType.ts";

const p = (kind: string, why: string) => ({ kind, why }) as WebPick;

test("the reason someone gives decides the type, and two of the same beat one", () => {
  assert.equal(typeFromThree([p("restaurant", "food"), p("restaurant", "food"), p("bar", "late")]), "connoisseur");
  assert.equal(typeFromThree([p("restaurant", "back"), p("coffee", "back"), p("bar", "room")]), "loyalist");
  assert.equal(typeFromThree([p("restaurant", "secret"), p("restaurant", "secret"), p("restaurant", "cheap")]), "gem");
});

test("three kinds of place for three different reasons is an explorer", () => {
  assert.equal(typeFromThree([p("restaurant", "food"), p("coffee", "room"), p("bar", "late")]), "explorer");
  assert.equal(typeFromThree([p("restaurant", "food"), p("coffee", "food"), p("bar", "late")]), "connoisseur");
});

test("on a tie the first place they thought of wins", () => {
  assert.equal(typeFromThree([p("restaurant", "trip"), p("restaurant", "cheap"), p("restaurant", "room")]), "globetrotter");
  assert.equal(typeFromThree([p("restaurant", "room"), p("restaurant", "cheap"), p("restaurant", "trip")]), "aesthete");
});

test("the kind of place counts too: cafés, bars, and a café in the morning is a ritual", () => {
  assert.equal(typeFromThree([p("coffee", "food"), p("coffee", "room"), p("coffee", "secret")]), "cafe");
  assert.equal(typeFromThree([p("bar", "food"), p("bar", "room"), p("bar", "secret")]), "cocktail");
  assert.equal(typeFromThree([p("coffee", "mornings"), p("coffee", "mornings"), p("bar", "late")]), "ritual");
  assert.equal(typeFromThree([p("restaurant", "mornings"), p("restaurant", "mornings"), p("bar", "late")]), "brunch");
});

test("every answer leads to a type that has a card and a line, and never to First Edition or The Newcomer", () => {
  const all = WEB_KINDS.flatMap((k) => WEB_WHYS.map((w) => p(k.key, w.key)));
  const seen = new Set<string>();
  for (const a of all) for (const b of all) for (const c of all) {
    const key = typeFromThree([a, b, c]);
    seen.add(key);
    assert.ok(webTypeKeys.includes(key) && TYPES[key], key);
  }
  assert.ok(!seen.has("first") && !seen.has("newcomer"));
  // Everything else can be reached; these three need verdicts or a history, so only the app gives them.
  assert.deepEqual([...seen].sort(), webTypeKeys.filter((k) => !["newcomer", "critic", "enthusiast"].includes(k)).sort());
});

test("only three whole answers are read", () => {
  assert.equal(validPicks([p("bar", "late"), p("bar", "late")]), null);
  assert.equal(validPicks([p("bar", "late"), p("bar", "late"), p("pub", "late")]), null);
  assert.equal(validPicks([p("bar", "late"), p("bar", "late"), p("bar", "loud")]), null);
  assert.equal(validPicks("x"), null);
  assert.equal(validPicks([p("bar", "late"), p("coffee", "room"), { kind: "restaurant", why: "food", name: "x" }])?.length, 3);
});

test("the picture for a chat is a PNG small enough for WhatsApp, for every type, and for nothing else", () => {
  for (const key of webTypeKeys) {
    const png = typePreview(key)!;
    assert.equal(png.subarray(1, 4).toString(), "PNG", key);
    assert.equal(png.readUInt32BE(16), 800);
    assert.ok(png.length < 300_000, `${key} is ${png.length} bytes`);
  }
  assert.equal(typePreview("first"), null);
  assert.equal(typePreview("../x"), null);
});

test("every type the page can show says why in plain words, for you and for a friend", async () => {
  const { webLine } = await import("../server/src/lib/webType.ts");
  for (const key of webTypeKeys.filter((k) => !["newcomer", "critic"].includes(k))) {
    assert.match(webLine(key), /^(You|Your|When you) /, key);
    assert.doesNotMatch(webLine(key, true), /\byou\b|\bYou\b|\bYour\b/, key);
  }
  assert.equal(webLine("loyalist", true), "When they love a place, they keep going back.");
  assert.equal(webLine("ritual", true), "Their weekend mornings start at a café.");
});
