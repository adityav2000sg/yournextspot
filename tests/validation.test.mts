import assert from "node:assert/strict";
import test from "node:test";
import { clip, listSchema, parseVisitDate, rankingsSchema, visitSchema } from "../server/src/lib/schemas.ts";

const place = { key: "I123", name: "Burnt Ends", experience: "restaurant", city: "Singapore", country: "SG" };
const visit = (extra: object = {}) => ({ place, visitDate: "2026-12-05T12:30:00Z", verdict: 5, ...extra });

test("dates that don't exist are refused instead of reaching the database as Invalid Date", () => {
  assert.equal(visitSchema.safeParse(visit({ visitDate: "2026-13-01" })).success, false);
  assert.equal(visitSchema.safeParse(visit({ visitDate: "2026-02-30" })).success, false);
  assert.equal(visitSchema.safeParse(visit({ visitDate: "yesterday" })).success, false);
  assert.equal(parseVisitDate("2026-00-10"), null);
});

test("a plain day is stored at noon UTC, so it's the same day everywhere", () => {
  const r = visitSchema.parse(visit({ visitDate: "2024-02-29" }));
  assert.equal(r.visitDate.toISOString(), "2024-02-29T12:00:00.000Z");
  const full = visitSchema.parse(visit({ visitDate: "2026-12-05T23:10:00+08:00" }));
  assert.equal(full.visitDate.toISOString(), "2026-12-05T15:10:00.000Z");
});

test("long answers are kept up to 4,000 characters, and at most 20 of them", () => {
  const long = "a".repeat(5000);
  const answers: Record<string, string> = { "The dish": "x".repeat(3000), Long: long };
  for (let i = 0; i < 30; i++) answers[`q${i}`] = "yes";
  const r = visitSchema.parse(visit({ answers }));
  assert.equal(Object.keys(r.answers).length, 20);
  assert.equal(r.answers["The dish"].length, 3000, "300+ characters is fine now");
  assert.equal(r.answers.Long.length, 4000);
});

test("a long note is cut to 4,000 characters, not refused", () => {
  const r = visitSchema.parse(visit({ note: "n".repeat(9000) }));
  assert.equal(r.note!.length, 4000);
  assert.equal(visitSchema.parse(visit({ note: "short" })).note, "short");
});

test("more than 20 companions or vibes keeps the first 20", () => {
  const names = Array.from({ length: 25 }, (_, i) => `Friend ${i}`);
  const vibes = Array.from({ length: 30 }, (_, i) => `vibe ${i}`);
  const r = visitSchema.parse(visit({ withNames: names, vibes }));
  assert.deepEqual(r.withNames, names.slice(0, 20));
  assert.deepEqual(r.vibes, vibes.slice(0, 20));
  const defaults = visitSchema.parse(visit());
  assert.deepEqual(defaults.withNames, []);
  assert.deepEqual(defaults.vibes, []);
  assert.deepEqual(defaults.answers, {});
});

test("over-long place fields are cut, never a reason to drop the visit", () => {
  const r = visitSchema.parse(visit({ place: { ...place, name: "N".repeat(400), area: "A".repeat(300), country: "Singapore" }, moment: "M".repeat(80) }));
  assert.equal(r.place.name.length, 160);
  assert.equal(r.place.area!.length, 100);
  assert.equal(r.place.country, "Sin");
  assert.equal(r.moment!.length, 40);
});

test("the verdict and the place's kind are still checked", () => {
  assert.equal(visitSchema.safeParse(visit({ verdict: 9 })).success, false);
  assert.equal(visitSchema.safeParse(visit({ place: { ...place, experience: "club" } })).success, false);
});

test("list names are cut to 80 characters and lists can hold 5,000 places", () => {
  const items = Array.from({ length: 5200 }, (_, i) => ({ placeKey: `P${i}`, place: { ...place, key: `P${i}` } }));
  const r = listSchema.parse({ name: "  " + "L".repeat(120) + "  ", emoji: "🍜", items });
  assert.equal(r.name.length, 80);
  assert.equal(r.items.length, 5000);
  assert.equal(r.items[0].placeKey, "P0");
  assert.equal(listSchema.parse({ name: "Date night", items: items.slice(0, 600) }).items.length, 600, "over the old 500 limit");
  assert.equal(listSchema.safeParse({ name: "   ", items: [] }).success, false, "a list still needs a name");
});

test("cutting never splits an emoji in half", () => {
  assert.equal(clip("ab😀", 3), "ab");
  assert.equal(clip("ab😀", 4), "ab😀");
  assert.equal(clip("abc", 10), "abc");
});

test("a ranking keeps its order, once per place, and drops kinds it doesn't know", () => {
  const r = rankingsSchema.parse({ rankings: { restaurant: ["b", "a", "b"], spa: ["x"] } });
  assert.deepEqual(r.rankings, { restaurant: ["b", "a"], coffee: [], bar: [] });
  assert.equal(rankingsSchema.safeParse({ rankings: { bar: [1] } }).success, false);
  assert.equal(rankingsSchema.safeParse({}).success, false);
});
