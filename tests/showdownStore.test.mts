import assert from "node:assert/strict";
import test from "node:test";
import { createRoom, getRoom, restoreRooms, snapshotRooms } from "../server/src/lib/showdown.ts";

test("Showdown rooms survive a restart: snapshot, then restore with their clocks", () => {
  const r = createRoom("Maya", "dinner").room;
  const snap = snapshotRooms().find((x) => x.code === r.code)!;
  assert.ok(snap && !("timer" in snap) && !("waiters" in snap));
  // Pretend it's a different server: same data under a new code.
  const moved = { ...JSON.parse(JSON.stringify(snap)), code: "ZZZZZ9" };
  assert.equal(restoreRooms([moved]), 1);
  const back = getRoom("ZZZZZ9");
  assert.equal(back.players[0].name, "Maya");
  assert.ok(back.waiters instanceof Set);
  // Too old, or already live: skipped.
  assert.equal(restoreRooms([{ ...moved, code: "ZZZZZ8", touchedAt: Date.now() - 3 * 3_600_000 }]), 0);
  assert.equal(restoreRooms([moved]), 0);
});
