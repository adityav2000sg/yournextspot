import assert from "node:assert/strict";
import test from "node:test";
import { slidingWindow } from "../server/src/lib/rateLimit.ts";
import { codeStem, friendCodeFor } from "../server/src/lib/friendCodes.ts";

test("a sliding window lets the limit through, then refuses until the oldest hit ages out", () => {
  const l = slidingWindow(3, 1000);
  assert.equal(l.take("u", 0), true);
  assert.equal(l.take("u", 100), true);
  assert.equal(l.take("u", 200), true);
  assert.equal(l.take("u", 300), false);
  assert.equal(l.take("someone else", 300), true, "limits are per key");
  assert.equal(l.take("u", 999), false);
  assert.equal(l.take("u", 1000), true, "the first hit is a full window old");
  assert.equal(l.take("u", 1050), false, "refused tries don't count, but the window is full again");
});

test("hit() counts misses without asking, allowed() asks without counting", () => {
  const l = slidingWindow(2, 60_000);
  assert.equal(l.allowed("ip", 0), true);
  l.hit("ip", 0);
  assert.equal(l.allowed("ip", 1), true);
  l.hit("ip", 2);
  assert.equal(l.allowed("ip", 3), false);
  assert.equal(l.allowed("ip", 60_001), true);
  l.reset();
  assert.equal(l.allowed("ip", 4), true);
});

test("new friend codes are a first name and four digits", () => {
  for (let i = 0; i < 50; i++) assert.match(friendCodeFor("Aditya Vaidya", 0), /^ADITYA\d{4}$/);
  assert.match(friendCodeFor("Zoë", 12), /^ZOE\d{5}$/);
  assert.match(friendCodeFor("x7h2kq9", 18), /^CHILI\d{6}$/);
  assert.equal(codeStem("  maya  "), "MAYA");
  assert.match(friendCodeFor("Christopher", 0), /^CHRISTO\d{4}$/, "11 characters at most, so the app's share card shows it");
  assert.ok(friendCodeFor("Christopher", 17).length <= 11);
  assert.ok(new Set(Array.from({ length: 40 }, () => friendCodeFor("Maya", 0))).size > 30, "codes are random, not sequential");
});
