import test from "node:test";
import assert from "node:assert/strict";
import { BEARD_GOAL, beardDay, beardPhotoPath, beardPicture, beardShare, say } from "../server/src/lib/beard.ts";

test("the day turns over at midnight in Dubai, and the start day is day 0", () => {
  assert.equal(beardDay(new Date("2026-12-31T05:00:00Z")), 0);
  assert.equal(beardDay(new Date("2026-12-31T19:59:00Z")), 0);
  assert.equal(beardDay(new Date("2026-12-31T20:00:00Z")), 1, "midnight in Dubai");
  assert.equal(beardDay(new Date("2027-01-10T12:00:00Z")), 10);
  assert.equal(beardDay(new Date("2026-12-01T00:00:00Z")), 0, "never before day 0");
});

test("the bar never runs past the end, and the count reads with commas", () => {
  assert.equal(beardShare(0), 0);
  assert.equal(beardShare(BEARD_GOAL / 2), 0.5);
  assert.equal(beardShare(BEARD_GOAL * 3), 1);
  assert.equal(say(12345), "12,345");
});

test("the picture for a chat is a PNG small enough for WhatsApp", () => {
  const png = beardPicture(3, 1204);
  assert.equal(png.readUInt32BE(16), 800);
  assert.ok(png.length < 300_000);
  assert.equal(beardPicture(3, 1204), png, "drawn once for a day and a count");
});

test("only the weekly photos can be asked for", () => {
  assert.ok(beardPhotoPath("week-2.jpg")?.endsWith("assets/beard/week-2.jpg"));
  assert.equal(beardPhotoPath("../../.env"), null);
  assert.equal(beardPhotoPath("week-2.jpg/../../x"), null);
});
