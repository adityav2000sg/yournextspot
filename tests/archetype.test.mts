import assert from "node:assert/strict";
import test from "node:test";
import zlib from "node:zlib";
import { archetype, type ArchVisit } from "../server/src/lib/archetype.ts";
import { glowsFor, png, renderStrip } from "../server/src/lib/cardArt.ts";

let day = 0;
const v = (o: Partial<ArchVisit>): ArchVisit => ({
  kind: "restaurant", moment: "Dinner", verdict: 4, city: "Singapore", area: "Tanjong Pagar", place: `p${day}`, name: `Place ${day}`,
  date: new Date(Date.UTC(2026, 10, 1 + day++)), ...o,
});

test("a few visits make a Newcomer", () => {
  assert.equal(archetype([v({}), v({})]).key, "newcomer");
});

test("late nights and bars make a Night Owl", () => {
  const visits = [...Array(6)].map(() => v({ kind: "bar", moment: "Late night" })).concat([v({}), v({})]);
  assert.equal(archetype(visits).title, "The Night Owl");
});

test("mostly cafés across many places make a Café Hopper", () => {
  const visits = [...Array(7)].map((_, i) => v({ kind: "coffee", moment: "Afternoon", place: `c${i}` })).concat([v({}), v({})]);
  assert.equal(archetype(visits).key, "cafe");
});

test("going back to the same few places makes a Loyalist, with a go-to and a usual", () => {
  const visits = [...Array(8)].map((_, i) => v({ place: i % 2 ? "a" : "b", name: i % 2 ? "Burnt Ends" : "Candlenut", order: i % 2 ? "Sanger, leeks" : "Buah keluak", moment: "Dinner" }));
  const a = archetype(visits);
  assert.equal(a.key, "loyalist");
  assert.ok(["Burnt Ends", "Candlenut"].includes(a.goTo));
  assert.ok(["Sanger", "Buah keluak"].includes(a.usual));
  assert.match(a.facts[0], /^Restaurants 100% · Coffee 0% · Bars 0%$/);
});

test("good-looking places make an Aesthete", () => {
  const visits = [...Array(6)].map((_, i) => v({ aesthetic: 3, place: `x${i}`, moment: "Lunch" }));
  assert.equal(archetype(visits).key, "aesthete");
});

test("the usual night out is named by day and meal", () => {
  const fri = (d: number) => new Date(Date.UTC(2026, 10, d));   // 6, 13, 20 Nov 2026 are Fridays
  const visits = [6, 13, 20].map((d) => v({ date: fri(d), moment: "Dinner" })).concat([v({ moment: "Lunch" })]);
  assert.equal(archetype(visits).peak, "Friday dinners");
});

test("the strip is a valid PNG of the right size at each scale", () => {
  for (const s of [1, 2, 3]) {
    const buf = renderStrip(s, glowsFor({ restaurant: 0.6, coffee: 0.3, bar: 0.1 }, [255, 120, 70]), null);
    assert.deepEqual([...buf.subarray(0, 8)], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    assert.equal(buf.readUInt32BE(16), 375 * s);
    assert.equal(buf.readUInt32BE(20), 123 * s);
  }
});

test("png round-trips its pixels", () => {
  const px = new Uint8Array([255, 0, 0, 0, 255, 0, 0, 0, 255, 9, 9, 9]);
  const buf = png(2, 2, px);
  const idatAt = buf.indexOf("IDAT");
  const len = buf.readUInt32BE(idatAt - 4);
  const raw = zlib.inflateSync(buf.subarray(idatAt + 4, idatAt + 4 + len));
  assert.deepEqual([...raw], [0, 255, 0, 0, 0, 255, 0, 0, 0, 0, 255, 9, 9, 9]);
});
