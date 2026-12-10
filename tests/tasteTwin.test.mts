import { test } from "node:test";
import assert from "node:assert/strict";
import { compareTaste, pickTwin, type TwinVisit } from "../server/src/lib/tasteTwin.ts";

const v = (name: string, verdict: number, extra: Partial<TwinVisit> = {}): TwinVisit => ({
  applePlaceId: null, customName: name, customCategory: "restaurant", city: "Dubai", lat: null, lng: null,
  verdict, visitDate: new Date("2026-11-01T12:00:00Z"), ...extra,
});

test("same verdicts everywhere is 100% agreement", () => {
  const m = compareTaste([v("A", 5), v("B", 3), v("C", 4)], [v("A", 5), v("B", 3), v("C", 4)]);
  assert.equal(m.shared, 3);
  assert.equal(m.agreement, 100);
  assert.deepEqual(m.bothLoved.map((x) => x.name), ["A"]);
  assert.equal(m.splits.length, 0);
});

test("Never again against Obsessed is 0, and it's the biggest split", () => {
  const m = compareTaste([v("A", 1), v("B", 4)], [v("A", 5), v("B", 4)]);
  assert.equal(m.shared, 2);
  assert.equal(m.agreement, 50);
  assert.deepEqual(m.splits[0], { name: "A", city: "Dubai", mine: 1, theirs: 5 });
});

test("only places you've both been count, and the latest verdict wins", () => {
  const mine = [v("A", 2, { visitDate: new Date("2026-01-01") }), v("A", 5, { visitDate: new Date("2026-06-01") }), v("Only mine", 5)];
  const m = compareTaste(mine, [v("a", 5), v("Only theirs", 1)]);
  assert.equal(m.shared, 1);
  assert.equal(m.agreement, 100);
});

test("the same Apple place under different names matches", () => {
  const m = compareTaste([v("Cherry House", 5, { applePlaceId: "I1" })], [v("Cherry House Cafe", 4, { applePlaceId: "I1" })]);
  assert.equal(m.shared, 1);
});

test("a twin needs 3 shared places, and a few lucky matches don't beat many close ones", () => {
  const few = { shared: 3, agreement: 100, bothLoved: [], splits: [] };
  const many = { shared: 20, agreement: 90, bothLoved: [], splits: [] };
  const two = { shared: 2, agreement: 100, bothLoved: [], splits: [] };
  assert.equal(pickTwin([{ friend: "few", match: few }, { friend: "many", match: many }])?.friend, "many");
  assert.equal(pickTwin([{ friend: "two", match: two }]), null);
});

test("sharedPlaces: every place both logged, latest verdicts and counts, both-loved first", async () => {
  const { sharedPlaces } = await import("../server/src/lib/tasteTwin.ts");
  const d = (s: string) => new Date(`2026-${s}T12:00:00Z`);
  const mine = [v("Candlenut", 5, { visitDate: d("11-01") }), v("Candlenut", 3, { visitDate: d("10-01") }),
                v("Atlas", 2, { visitDate: d("12-01") }), v("Only mine", 5)];
  const theirs = [v("Candlenut", 4, { visitDate: d("09-01") }), v("Atlas", 3, { visitDate: d("12-05") }), v("Only theirs", 5)];
  const s = sharedPlaces(mine, theirs);
  assert.deepEqual(s.map((x) => x.mine.customName), ["Candlenut", "Atlas"]);
  assert.equal(s[0].mine.verdict, 5);       // my latest, not my first
  assert.equal(s[0].myCount, 2);
  assert.equal(s[0].theirCount, 1);
  assert.equal(s[1].at.toISOString(), d("12-05").toISOString());
});

test("sharedPlaces: the same venue by Apple ID even with different names", async () => {
  const { sharedPlaces } = await import("../server/src/lib/tasteTwin.ts");
  const s = sharedPlaces([v("Burnt Ends", 5, { applePlaceId: "I1" })], [v("Burnt Ends SG", 4, { applePlaceId: "I1" })]);
  assert.equal(s.length, 1);
});
