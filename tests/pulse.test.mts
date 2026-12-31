import assert from "node:assert/strict";
import test from "node:test";
import { nextPulse } from "../server/src/lib/pulse.ts";

test("asks often after a change, ever slower while nothing happens, and often again once Chili is reopened", () => {
  const ask = (id: string, from: number, seconds: number, stamp: string, base = 6) => {
    let t = from, n = 0, every = 0;
    while (t < from + seconds * 1000) { every = nextPulse(id, stamp, t, base); t += every * 1000; n++; }
    return { t, n, every };
  };
  let r = ask("a", 0, 59, "x"); assert.equal(r.every, 6);
  r = ask("a", r.t, 1200, "x"); assert.equal(r.every, 30);
  assert.equal(nextPulse("a", "y", r.t), 6, "something changed");
  r = ask("a", r.t + 6000, 1200, "y"); assert.equal(r.every, 30);
  assert.equal(nextPulse("a", "y", r.t + 60_000), 6, "closed for a while");
  // Ten minutes in front of you is about 42 asks, not 100.
  const ten = ask("b", 0, 600, "x").n;
  assert.ok(ten > 35 && ten < 50, String(ten));
  // Turned down in Railway: never faster than that, never past what the app takes.
  assert.equal(nextPulse("c", "x", 0, 60), 60);
  assert.equal(ask("c", 60_000, 1200, "x", 60).every, 120);
});
