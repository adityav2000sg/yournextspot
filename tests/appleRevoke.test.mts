import assert from "node:assert/strict";
import test from "node:test";
import { openToken, sealToken, appleRevokeReady } from "../server/src/lib/appleRevoke.ts";

test("the Apple refresh token round-trips through encryption and isn't stored in the clear", () => {
  const sealed = sealToken("com.adityavaidya.chili|r.abc123");
  assert.ok(!sealed.includes("abc123"));
  assert.equal(openToken(sealed), "com.adityavaidya.chili|r.abc123");
});

test("without a key, revocation reports itself as not set up", () => {
  assert.equal(appleRevokeReady(), Boolean(process.env.APPLE_SIGNIN_KEY_ID && process.env.APPLE_SIGNIN_PRIVATE_KEY));
});
