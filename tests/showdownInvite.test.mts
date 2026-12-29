import { test } from "node:test";
import assert from "node:assert/strict";
import { pickInvitees } from "../server/src/lib/showdownInvite.ts";

const base = { inviterId: "me", friends: new Set(["a", "b", "c", "d"]), blocked: new Set(["d"]), inRoom: new Set(["c"]), seats: 10 };

test("only friends who aren't blocked or already playing, each once", () => {
  assert.deepEqual(pickInvitees(["a", "b", "a", "c", "d", "stranger", "me", 7, ""], base), ["a", "b"]);
});

test("never more than the seats left", () => {
  assert.deepEqual(pickInvitees(["a", "b"], { ...base, seats: 1 }), ["a"]);
  assert.deepEqual(pickInvitees(["a", "b"], { ...base, seats: 0 }), []);
});

test("anything that isn't a list invites nobody", () => {
  assert.deepEqual(pickInvitees("a", base), []);
  assert.deepEqual(pickInvitees(undefined, base), []);
});
