import assert from "node:assert/strict";
import test from "node:test";
import { attachHitStore, namedLimiters, replayHit, slidingWindow } from "../server/src/lib/rateLimit.ts";
import { addDays, cleanSource, joinedAlert, kFactor, sgDay, sgDayEnd } from "../server/src/lib/growthDays.ts";

test("named limiters report hits to the store and take replayed hits back", () => {
  const seen: string[] = [];
  attachHitStore({ record: (name, key) => seen.push(`${name}:${key}`) });
  const l = slidingWindow(2, 60_000, "test.persist");
  const now = Date.now();
  assert.equal(l.take("u", now), true);
  assert.deepEqual(seen, ["test.persist:u"]);
  attachHitStore(null);
  assert.ok(namedLimiters().some((n) => n.name === "test.persist" && n.windowMs === 60_000));
  // After a restart the stored hit comes back: one more is allowed, then the cap holds.
  const fresh = slidingWindow(2, 60_000, "test.replay");
  replayHit("test.replay", "u", now - 1_000);
  replayHit("test.replay", "u", now - 120_000); // older than the window: ignored
  assert.equal(fresh.take("u", now), true);
  assert.equal(fresh.take("u", now), false);
  replayHit("nobody", "u", now); // unknown names are ignored
});

test("unnamed limiters stay memory-only", () => {
  const seen: string[] = [];
  attachHitStore({ record: (name) => seen.push(name) });
  slidingWindow(1, 1000).take("x");
  attachHitStore(null);
  assert.deepEqual(seen, []);
});

test("Singapore days", () => {
  assert.equal(sgDay(new Date("2026-12-14T15:59:00Z")), "2026-12-14");
  assert.equal(sgDay(new Date("2026-12-14T16:00:00Z")), "2026-12-15");
  assert.equal(sgDayEnd("2026-12-14").toISOString(), "2026-12-14T16:00:00.000Z");
  assert.equal(addDays("2026-12-31", 1), "2027-01-01");
  assert.equal(addDays("2026-03-01", -1), "2026-02-28");
});

test("viral factor and sources", () => {
  assert.equal(kFactor(30, 100), 0.3);
  assert.equal(kFactor(5, 0), null);
  assert.equal(cleanSource("invite"), "invite");
  assert.equal(cleanSource("guide"), "guide");
  assert.equal(cleanSource("facebook"), null);
});

test("joined alert uses the first name only", () => {
  assert.equal(joinedAlert("Sam Lee").title, "Sam just joined Chili");
  assert.equal(joinedAlert("  ").title, "Someone you know just joined Chili");
});
