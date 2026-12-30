import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

process.env.INSTAGRAM_APP_SECRET = "made-up";
const ig = await import("../server/src/lib/instagram.ts");
const wrap = (...messaging: unknown[]) => ({ object: "instagram", entry: [{ id: "1", time: 1, messaging }] });

test("off until it's switched on and every secret is there", () => {
  const keep = { ...process.env };
  for (const k of ["INSTAGRAM_INBOX", "INSTAGRAM_TOKEN", "INSTAGRAM_VERIFY_TOKEN"]) delete process.env[k];
  assert.equal(ig.inboxOn(), false); assert.equal(ig.canVerify(), false); assert.equal(ig.rightVerifyToken(""), false);
  process.env.INSTAGRAM_TOKEN = "t"; process.env.INSTAGRAM_VERIFY_TOKEN = "v";
  assert.equal(ig.inboxOn(), false); assert.equal(ig.rightVerifyToken("v"), true); assert.equal(ig.rightVerifyToken("w"), false);
  process.env.INSTAGRAM_INBOX = "1"; assert.equal(ig.inboxOn(), true);
  process.env = keep;
});

test("only what Meta signed is heard", () => {
  const body = Buffer.from('{"a":1}'), good = `sha256=${crypto.createHmac("sha256", "made-up").update(body).digest("hex")}`;
  assert.equal(ig.signedByMeta(body, good), true);
  assert.equal(ig.signedByMeta(Buffer.from('{"a":2}'), good), false);
  assert.equal(ig.signedByMeta(body, undefined), false); assert.equal(ig.signedByMeta(undefined, good), false);
  assert.equal(ig.signedByMeta(body, good, ""), false);
});

test("a Reel is read; words, our own answers and nonsense aren't", () => {
  const reel = { type: "ig_reel", payload: { reel_video_id: "9", title: "📍 Burnt Ends, Singapore", url: "https://lookaside.fbsbx.com/ig_messaging_cdn/?asset_id=1" } };
  assert.deepEqual(ig.readDelivery(wrap({ sender: { id: "77" }, message: { mid: "m1", attachments: [reel] } })), [{ from: "77", ref: null, reels: [{ id: "m1", title: "📍 Burnt Ends, Singapore", link: null }] }]);
  assert.deepEqual(ig.readDelivery(wrap({ sender: { id: "77" }, message: { mid: "m2", text: "hello, about our deal" } })), []);
  assert.deepEqual(ig.readDelivery(wrap({ sender: { id: "77" }, message: { mid: "m3", is_echo: true, attachments: [reel] } })), []);
  assert.deepEqual(ig.readDelivery(wrap({ sender: { id: "77" }, message: { mid: "m4", attachments: [{ type: "image", payload: { url: "https://x" } }] } })), []);
  for (const junk of [null, 4, "x", {}, { object: "instagram", entry: 5 }, wrap(null, 1, {}), { object: "page", entry: [] }]) assert.deepEqual(ig.readDelivery(junk), []);
  // An address that still opens is kept; a file on Meta's servers isn't, nor anything that only looks like Instagram.
  const link = (url: string) => ig.readDelivery(wrap({ sender: { id: "1" }, message: { mid: "m", attachments: [{ type: "share", payload: { url } }] } }))[0].reels[0].link;
  assert.equal(link("https://www.instagram.com/reel/abc/?igsh=me"), "https://www.instagram.com/reel/abc/");
  assert.equal(link("https://instagram.com.evil.test/reel/abc/"), null); assert.equal(link("javascript:1"), null);
});

test("the link's code is found wherever Meta puts it", () => {
  for (const e of [{ referral: { ref: "r" } }, { message: { mid: "m", text: "hi", referral: { ref: "r" } } }, { postback: { referral: { ref: "r" } } }])
    assert.equal(ig.readDelivery(wrap({ sender: { id: "5" }, ...e }))[0].ref, "r");
});

test("a kept token can't be read without the secret", () => {
  const s = ig.seal("the-token");
  assert.ok(!s.includes("the-token")); assert.equal(ig.unseal(s), "the-token");
  process.env.INSTAGRAM_APP_SECRET = "another"; assert.equal(ig.unseal(s), null); process.env.INSTAGRAM_APP_SECRET = "made-up";
  assert.equal(ig.unseal("rubbish"), null);
});
