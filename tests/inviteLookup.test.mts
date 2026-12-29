import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanInviteCode, firstNameOf } from "../server/src/lib/inviteLookup.ts";

test("invite codes are cleaned the same way as the invite page", () => {
  assert.equal(cleanInviteCode("aditya-4821"), "ADITYA4821");
  assert.equal(cleanInviteCode("x".repeat(40)).length, 14);
  assert.equal(cleanInviteCode("<script>"), "SCRIPT");
});

test("only the first name is ever given out", () => {
  assert.equal(firstNameOf("Anousha Kapoor"), "Anousha");
  assert.equal(firstNameOf("  Mei  "), "Mei");
  assert.equal(firstNameOf(""), null);
  assert.equal(firstNameOf(null), null);
});
