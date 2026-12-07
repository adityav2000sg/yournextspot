import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import zlib from "node:zlib";
import { LEVELS, nextLine, spiceLevel } from "../server/src/lib/spice.ts";
import { POSTER_LEVELS, readMask, renderPoster, thermal } from "../server/src/lib/cardArt.ts";

test("levels follow spots and never skip", () => {
  assert.equal(spiceLevel(0).name, "Mild");
  assert.equal(spiceLevel(9).name, "Mild");
  assert.equal(spiceLevel(10).name, "Medium");
  assert.equal(spiceLevel(25).name, "Hot");
  assert.equal(spiceLevel(50).name, "Extra Hot");
  assert.equal(spiceLevel(100).name, "Reaper");
  assert.equal(spiceLevel(5000).name, "Reaper");
  assert.equal(spiceLevel(-3).name, "Mild");
  assert.equal(POSTER_LEVELS.length, LEVELS.length);
  for (let i = 1; i < POSTER_LEVELS.length; i++) {
    assert.ok(POSTER_LEVELS[i].peak > POSTER_LEVELS[i - 1].peak + 0.12, "each level's chili burns clearly hotter");
    assert.ok(POSTER_LEVELS[i].room > POSTER_LEVELS[i - 1].room, "and the card around it warms up");
  }
});

test("next-level line", () => {
  assert.equal(nextLine(spiceLevel(24)), "1 more spot to Hot.");
  assert.equal(nextLine(spiceLevel(40)), "10 more spots to Extra Hot.");
  assert.equal(spiceLevel(120).toNext, 0);
  assert.equal(nextLine(spiceLevel(120)), spiceLevel(120).line);
});

test("thermal ramp stays in chili colours: red always leads", () => {
  for (let t = 0; t <= 1.0001; t += 0.02) {
    const [r, g, b] = thermal(t);
    assert.ok(r >= g && r >= b, `red leads at ${t.toFixed(2)}`);
  }
  assert.deepEqual(thermal(2), thermal(1));
});

test("poster art is the size Wallet wants, and hotter levels are brighter", () => {
  const mix = { restaurant: 0.6, coffee: 0.3, bar: 0.1 };
  const mean = (buf: Buffer) => {
    assert.equal(buf.readUInt32BE(16), 358);
    assert.equal(buf.readUInt32BE(20), 448);
    const idat = buf.subarray(buf.indexOf("IDAT") + 4, buf.indexOf("IEND") - 8);
    const raw = zlib.inflateSync(idat);
    let s = 0;
    for (let i = 0; i < raw.length; i++) if (i % (358 * 3 + 1) !== 0) s += raw[i];
    return s / raw.length;
  };
  const mask = readMask(fs.readFileSync(new URL("../server/assets/pass/mark.alpha", import.meta.url)));
  const steps = [0, 1, 2, 3, 4].map((level) => mean(renderPoster(1, { mix, level }, mask)));
  for (let i = 1; i < steps.length; i++) assert.ok(steps[i] > steps[i - 1] * 1.15, `level ${i} is clearly hotter than ${i - 1}`);
  const mild = mean(renderPoster(1, { mix, level: 0 }, null));
  const reaper = mean(renderPoster(1, { mix, level: 4 }, null));
  assert.ok(reaper > mild);
});
