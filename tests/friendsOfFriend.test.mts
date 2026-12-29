import { test } from "node:test";
import assert from "node:assert/strict";
import { friendsOfFriend } from "../server/src/lib/social.ts";

test("friend's friends: status per person, people you can ask first", () => {
  const users = [
    { id: "a", displayName: "Zoe" },
    { id: "b", displayName: "Ben" },
    { id: "c", displayName: "Cai" },
    { id: "d", displayName: "Dee" },
    { id: "e", displayName: "Abe" },
  ];
  const rows = [
    { requesterId: "me", addresseeId: "a", status: "accepted" },
    { requesterId: "me", addresseeId: "b", status: "pending" },
    { requesterId: "c", addresseeId: "me", status: "pending" },
  ];
  const out = friendsOfFriend("me", users, rows).map(({ u, status }) => `${u.displayName}:${status}`);
  assert.deepEqual(out, ["Abe:none", "Dee:none", "Cai:incoming", "Ben:requested", "Zoe:friend"]);
});
