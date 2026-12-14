import assert from "node:assert/strict";
import test from "node:test";
import { isDue } from "../server/src/lib/buzzJob.ts";

const H = 3_600_000, now = Date.parse("2026-12-12T14:00:00Z");
const ago = (h: number) => new Date(now - h * H);

test("a city never read is due", () => assert.equal(isDue(undefined, now), true));
test("a good read waits a week", () => {
  assert.equal(isDue({ refreshedAt: ago(24), articles: 12 }, now), false);
  assert.equal(isDue({ refreshedAt: ago(7 * 24), articles: 12 }, now), true);
});
test("a read that found nothing tries again after 6 hours, not a week", () => {
  assert.equal(isDue({ refreshedAt: ago(2), articles: 0 }, now), false);
  assert.equal(isDue({ refreshedAt: ago(6), articles: 0 }, now), true);
  assert.equal(isDue({ refreshedAt: ago(5 * 24 + 12), articles: 0 }, now), true);
});
test("the first tick after a deploy retries a city whose last read found nothing", () => {
  assert.equal(isDue({ refreshedAt: ago(1), articles: 0 }, now, true), true);
  assert.equal(isDue({ refreshedAt: ago(1), articles: 9 }, now, true), false);
});
test("without AI the press is read daily, and a deploy retries cities with no mentions", () => {
  assert.equal(isDue({ refreshedAt: ago(25), articles: 40, mentions: 3 }, now, false, false), true);
  assert.equal(isDue({ refreshedAt: ago(20), articles: 40, mentions: 3 }, now, false, false), false);
  assert.equal(isDue({ refreshedAt: ago(1), articles: 40, mentions: 0 }, now, true, false), true);
});
