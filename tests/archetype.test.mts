import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import zlib from "node:zlib";
import { archetype, type ArchVisit } from "../server/src/lib/archetype.ts";
import { png, renderStrip } from "../server/src/lib/cardArt.ts";
import { CARD_COLOURS, colourFor } from "../server/src/lib/cardColours.ts";
import { TYPES, validTimeZone, weekdayIn } from "../server/src/lib/archetype.ts";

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
  assert.match(a.facts[0], /^Restaurants 100% · Cafés 0% · Bars 0%$/);
});

test("good-looking places make an Aesthete", () => {
  const visits = [...Array(6)].map((_, i) => v({ aesthetic: 3, place: `x${i}`, moment: "Lunch" }));
  assert.equal(archetype(visits).key, "aesthete");
});

test("the usual night out is named by its day", () => {
  const fri = (d: number) => new Date(Date.UTC(2026, 10, d));   // 6, 13, 20 Nov 2026 are Fridays
  const visits = [6, 13, 20].map((d) => v({ date: fri(d), moment: "Dinner" })).concat([v({ moment: "Lunch" })]);
  assert.equal(archetype(visits).peak, "Fridays");
});

test("the strip is a valid PNG of the right size at each scale", () => {
  for (const s of [1, 2, 3]) {
    const buf = renderStrip(s, [104, 20, 36], null);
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

test("every eating type has its own card colour, and text reads on it", () => {
  const lum = (c: number[]) => {
    const f = (v: number) => { const x = v / 255; return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4; };
    return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2]);
  };
  const contrast = (a: number[], b: number[]) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
  for (const k of Object.keys(TYPES)) assert.ok(CARD_COLOURS[k], `${k} has a colour`);
  const seen = new Set<string>();
  for (const [k, c] of Object.entries(CARD_COLOURS)) {
    assert.ok(!seen.has(c.bg.join()), `${k} colour is unique`); seen.add(c.bg.join());
    assert.ok(contrast(c.fg, c.bg) >= 4.5, `${k} text contrast ${contrast(c.fg, c.bg).toFixed(2)}`);
    assert.ok(contrast(c.label, c.bg) >= 3, `${k} label contrast ${contrast(c.label, c.bg).toFixed(2)}`);
    const [r, g, b] = c.bg;
    assert.ok(!(b > r + 10 && b > g), `${k} isn't blue or purple`);
  }
  assert.equal(colourFor("nope").name, "Wine and Rose Gold");
});

test("every eating type has its card art drawn: the poster, the strip and Passport's wide card", () => {
  const dir = new URL("../server/assets/pass/cards/", import.meta.url);
  for (const k of Object.keys(CARD_COLOURS)) {
    for (const kind of ["poster", "strip", "wide"]) for (const sc of [2, 3]) {
      const f = new URL(`${k}-${kind}@${sc}x.png`, dir);
      assert.ok(fs.existsSync(f), `${k}-${kind}@${sc}x.png is there`);
      assert.ok(fs.statSync(f).size < 400_000, `${k}-${kind}@${sc}x.png stays small enough for a pass`);
    }
  }
});

test("Usually out is the day with the most visits, whatever the meal", () => {
  const at = (d: number, moment = "Dinner") => v({ moment, date: new Date(Date.UTC(2026, 10, d, 9)) });   // 1 Nov 2026 is a Sunday
  // Three Sunday dinners, but five Thursdays spread over meals.
  const visits = [at(1), at(8), at(15), at(5, "Lunch"), at(12, "Lunch"), at(19, "Coffee"), at(26), at(5, "")];
  assert.equal(archetype(visits).peak, "Thursdays");
  assert.equal(archetype([at(1), at(8), at(15), at(5), at(12), at(19)]).peak, "Thursdays and Sundays");
  assert.equal(archetype([at(1), at(8)]).peak, "", "two visits say nothing yet");
  assert.equal(archetype([1, 2, 3].flatMap((d) => [at(d), at(d + 7), at(d + 14)])).peak, "", "three level days: no busiest one");
});

test("Usually out counts the weekday where the person is", () => {
  // Friday 15:30 UTC is Friday 23:30 in Singapore but already Saturday 04:30 in Auckland.
  const late = () => v({ moment: "Dinner", date: new Date(Date.UTC(2026, 10, 6, 15, 30)) });
  const visits = [late(), late(), late()];
  assert.equal(archetype(visits).peak, "Fridays", "UTC by default");
  assert.equal(archetype(visits, { timeZone: "Asia/Singapore" }).peak, "Fridays");
  assert.equal(archetype(visits, { timeZone: "Pacific/Auckland" }).peak, "Saturdays");
  assert.equal(archetype(visits, { timeZone: "Not/AZone" }).peak, "Fridays", "an unknown zone falls back to UTC");
  assert.equal(validTimeZone("America/Los_Angeles"), "America/Los_Angeles");
  assert.equal(validTimeZone("Mars/Olympus"), null);
  assert.equal(validTimeZone(42), null);
  assert.equal(weekdayIn(new Date(Date.UTC(2026, 10, 6, 23, 30)), "Asia/Singapore"), 6);
  assert.equal(weekdayIn(new Date(Date.UTC(2026, 10, 7, 3, 0)), "America/Los_Angeles"), 5);
});
