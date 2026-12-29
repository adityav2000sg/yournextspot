import { test } from "node:test";
import assert from "node:assert/strict";
import { usernameProblem, cleanUsername } from "../server/src/lib/usernames.ts";
import { alertGroup } from "../server/src/lib/push.ts";
import { mergeActivity, rankPeople } from "../server/src/routes/people.ts";
import { pushText } from "../server/src/lib/pushText.ts";

test("usernames: shape, reserved names and the word filter", () => {
  assert.equal(usernameProblem("maya.eats"), null);
  assert.equal(usernameProblem("@Maya_42"), null);
  assert.equal(cleanUsername("@Maya_42"), "maya_42");
  assert.match(usernameProblem("ab")!, /3 to 20/);
  assert.match(usernameProblem("a".repeat(21))!, /3 to 20/);
  assert.match(usernameProblem("maya eats")!, /letters, numbers/);
  assert.match(usernameProblem("maya-eats")!, /letters, numbers/);
  assert.match(usernameProblem(".maya")!, /middle/);
  assert.match(usernameProblem("maya_")!, /middle/);
  assert.match(usernameProblem("ma..ya")!, /middle/);
  assert.match(usernameProblem("123456")!, /letter/);
  for (const u of ["chili", "Chili_Official", "chili.team", "admin", "support", "yournextspot1", "foodsupport"]) assert.ok(usernameProblem(u), u);
  assert.ok(usernameProblem(Buffer.from("Y3VudA==", "base64").toString() + "_lord"));
});

test("alert switches: each push kind sits under one Friends switch", () => {
  assert.equal(alertGroup("friends"), "requests");
  assert.equal(alertGroup("chili"), "likes");
  assert.equal(alertGroup("comment"), "comments");
  assert.equal(alertGroup("showdown"), "showdowns");
  assert.equal(alertGroup("list"), "lists");
  assert.equal(alertGroup("outing"), null);
  assert.equal(alertGroup("hottakes"), null);
});

test("activity: newest first, blocked and banned left out, one page", () => {
  const by = (id: string) => ({ id, displayName: id, avatarAt: null, username: null });
  const at = (m: number) => new Date(Date.UTC(2026, 11, 17, 10, m));
  const items = mergeActivity([
    [{ id: "like:1", kind: "like", by: by("a"), createdAt: at(1) }, { id: "like:2", kind: "like", by: by("x"), createdAt: at(9) }],
    [{ id: "comment:1", kind: "comment", by: by("b"), text: "yum", createdAt: at(5) }],
    [{ id: "request:1", kind: "request", by: by("banned"), createdAt: at(7) }],
  ], new Set(["x"]), new Set(["banned"]), 10);
  assert.deepEqual(items.map((i) => i.id), ["comment:1", "like:1"]);
  assert.equal(mergeActivity([Array.from({ length: 80 }, (_, i) => ({ id: `l${i}`, kind: "like" as const, by: by("a"), createdAt: at(i % 59) }))], new Set(), new Set()).length, 50);
});

test("people search: exact username first, then starts-with, then names", () => {
  const p = (username: string | null, displayName: string) => ({ username, displayName });
  const out = rankPeople("maya", [p("sam", "Maya Tan"), p("mayaeats", "M"), p("maya", "Maya L")]);
  assert.deepEqual(out.map((x) => x.username), ["maya", "mayaeats", "sam"]);
});

test("likes, not chilis, in every language", () => {
  for (const l of ["en", "es", "pt-BR", "pt-PT", "pl"] as const) {
    const t = pushText.chili("Maya", "Atlas", l).title;
    assert.ok(!/chili/i.test(t), t);
    assert.ok(t.includes("Atlas") && t.includes("Maya"), t);
  }
  assert.equal(pushText.chili("Maya", "Atlas", "en").title, "Maya liked your visit to Atlas");
});
