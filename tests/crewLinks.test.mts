import { test } from "node:test";
import assert from "node:assert/strict";
import { CREW_LINK_MS, crewLinkExpired, crewToken, crewUrl } from "../server/src/lib/crewLinks.ts";
import { pushText } from "../server/src/lib/pushText.ts";

test("a crew link runs out after 30 days", () => {
  const createdAt = new Date("2026-12-28T00:00:00Z");
  assert.equal(crewLinkExpired({ createdAt }, createdAt.getTime() + CREW_LINK_MS - 1), false);
  assert.equal(crewLinkExpired({ createdAt }, createdAt.getTime() + CREW_LINK_MS), true);
});

test("only a real token is looked up", () => {
  assert.equal(crewToken("abcDEF123_-xyz90"), "abcDEF123_-xyz90");
  for (const bad of ["", "short", "abcDEF123_-xyz901", "abcDEF123_-xyz9'", undefined, ["abcDEF123_-xyz90"]]) assert.equal(crewToken(bad), null);
});

test("a crew link is an invite link, so older apps still make you friends", () => {
  const u = new URL(crewUrl("https://chili.test", "MAYA4821", "kkkkkkkkkkkkkkkk", "abcDEF123_-xyz90"));
  assert.equal(u.pathname, "/invite/MAYA4821");
  assert.equal(u.searchParams.get("k"), "kkkkkkkkkkkkkkkk");
  assert.equal(u.searchParams.get("c"), "abcDEF123_-xyz90");
});

test("joining is announced in every language", () => {
  for (const l of ["en", "es", "pt-BR", "pt-PT", "pl"] as const) {
    const t = pushText.crewJoined("Sam", "Thursday lot", l);
    assert.ok(t.title.includes("Sam") && t.title.includes("Thursday lot") && t.body);
  }
});
