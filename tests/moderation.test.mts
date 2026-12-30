import assert from "node:assert/strict";
import test from "node:test";
import { bannedMay, CUT_OFF, removalEmail } from "../server/src/lib/moderation.ts";
import { isRealEmail, placeholderEmail } from "../server/src/lib/placeholderEmail.ts";
import { writeTo } from "../server/src/routes/pages.ts";

test("a banned account may do what only touches itself", () => {
  for (const [m, p] of [
    ["GET", "/api/native/feed"], ["DELETE", "/api/native/me"], ["GET", "/api/native/me/export"], ["PUT", "/api/native/me"], ["PUT", "/api/native/visits/abc?x=1"],
    ["POST", "/api/native/reports"], ["POST", "/api/native/blocks/u1"], ["PUT", "/api/native/lists/l1"], ["POST", "/api/native/crews/c1/leave"], ["POST", "/api/native/auth/signout"],
  ]) assert.equal(bannedMay(m, p), true, `${m} ${p}`);
});

test("and nothing that reaches anyone else", () => {
  for (const [m, p] of [
    ["POST", "/api/native/visits/v1/comments"], ["PUT", "/api/native/visits/v1/chili"], ["POST", "/api/native/friends/invite"], ["PUT", "/api/native/follow/u1"],
    ["POST", "/api/native/chats/with/u1/messages"], ["PUT", "/api/native/outings/by-visit/k"], ["POST", "/api/native/lists/l1/share"], ["DELETE", "/api/native/crews/c1/link"],
    ["POST", "/api/native/hot-takes"], ["POST", "/api/native/something-new"], ["POST", "/api/reviews"], ["PUT", "/api/native/city-guides/g1"],
  ]) assert.equal(bannedMay(m, p), false, `${m} ${p}`);
});

test("whoever loses something is told what, why and how to object, in their language", () => {
  for (const lang of ["en", "es", "pt-BR", "pt-PT", "pl"] as const) {
    for (const r of [{ kind: "comment", name: "rude words" }, { kind: "message", name: "rude words" }, { kind: "visit", name: "rude words" }, { kind: "ban" }] as const) {
      assert.match(removalEmail(r, lang, "a@example.com").text, /a@example\.com/);
      const { subject, text } = removalEmail(r, lang);
      assert.ok(subject.length > 10 && text.split("\n\n").length >= 2);
      if ("name" in r) assert.match(text, /rude words/);
      assert.doesNotMatch(subject + text, /—|undefined/);
    }
  }
  assert.match(removalEmail({ kind: "comment", name: "x" }, "en").text, /reply to this email/);
  assert.equal(CUT_OFF.code, "banned");
});

test("made-up addresses can't be written to or signed in with", () => {
  assert.equal(isRealEmail(placeholderEmail("apple-000123.AbC")), false);
  assert.equal(isRealEmail("someone@example.com"), true);
});

test("no address in the code: people are sent to Chili's own Instagram until Railway has one", () => {
  assert.match(writeTo(""), /instagram\.com\/chili\.app/);
  assert.match(writeTo("a@example.com"), /mailto:a@example\.com/);
});

test("the page for parents opens, says how to reach us and has no dashes", async () => {
  const { pagesRouter } = await import("../server/src/routes/pages.ts");
  const { default: express } = await import("express");
  const server = express().use(pagesRouter).listen(0);
  await new Promise((r) => server.once("listening", r));
  const r = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/parents`);
  const html = await r.text();
  server.closeAllConnections(); server.close();
  assert.equal(r.status, 200);
  assert.match(html, /aged 16 and over[\s\S]+116111/);
  assert.doesNotMatch(html.slice(html.indexOf("<main>")), /—|undefined/);
});
