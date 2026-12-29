import { test } from "node:test";
import assert from "node:assert/strict";
import { newer, pickMinVersion } from "../server/src/lib/appVersion.ts";

const now = Date.parse("2026-12-20T10:00:00Z");
const store = (version: string, minsAgo: number) => ({ version, released: new Date(now - minsAgo * 60_000) });

test("newer compares numerically", () => {
  assert.equal(newer("1.10", "1.9"), true);
  assert.equal(newer("1.3", "1.3.0"), false);
  assert.equal(newer("1.2", "1.3"), false);
});

test("a live App Store version becomes the minimum after the grace period", () => {
  assert.equal(pickMinVersion({ floor: "", force: true, graceMin: 30, store: store("1.3", 45), now }), "1.3");
  assert.equal(pickMinVersion({ floor: "", force: true, graceMin: 30, store: store("1.3", 10), now }), null);
});

test("FORCE_STORE_UPDATE=off leaves only the hand-set floor", () => {
  assert.equal(pickMinVersion({ floor: "", force: false, graceMin: 30, store: store("1.3", 600), now }), null);
  assert.equal(pickMinVersion({ floor: "1.2", force: false, graceMin: 30, store: store("1.3", 600), now }), "1.2");
});

test("the higher of floor and store wins; no lookup yet means no block", () => {
  assert.equal(pickMinVersion({ floor: "1.4", force: true, graceMin: 0, store: store("1.3", 600), now }), "1.4");
  assert.equal(pickMinVersion({ floor: "1.2", force: true, graceMin: 0, store: store("1.3", 600), now }), "1.3");
  assert.equal(pickMinVersion({ floor: "", force: true, graceMin: 0, store: null, now }), null);
});
