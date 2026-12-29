import assert from "node:assert/strict";
import test from "node:test";
import { momentDue, momentAlert, localParts } from "../server/src/lib/seasonal.ts";
import { weakest, latestRates, composeDaily } from "../server/src/lib/dailyNumbers.ts";

test("Hot Takes ready lands at 7pm on 20 Dec where you are, and only that evening", () => {
  // 20 Dec 11:00 UTC = 19:00 Singapore.
  assert.equal(momentDue("Asia/Singapore", new Date("2026-12-20T11:05:00Z"))?.id, "hottakes-ready");
  assert.equal(momentDue("Asia/Singapore", new Date("2026-12-20T10:05:00Z")), null, "6pm is too early");
  assert.equal(momentDue("Asia/Singapore", new Date("2026-12-20T14:30:00Z")), null, "10pm is quiet hours");
  assert.equal(momentDue("Europe/London", new Date("2026-12-20T11:05:00Z")), null, "still 11am in London");
  assert.equal(momentDue("Europe/London", new Date("2026-12-20T19:30:00Z"))?.id, "hottakes-ready");
  assert.equal(momentDue("Asia/Singapore", new Date("2026-12-28T12:00:00Z"))?.id, "hottakes-last");
});

test("New Year lands at 10am on 1 Jan local time, with the new year's number", () => {
  const m = momentDue("Asia/Singapore", new Date("2027-01-01T02:10:00Z"));
  assert.equal(m?.id, "newyear");
  assert.equal(m?.year, 2027);
  assert.equal(momentDue("America/New_York", new Date("2027-01-01T02:10:00Z")), null, "still 31 Dec in New York");
  assert.equal(localParts("Nowhere/Special", new Date("2027-01-01T02:10:00Z")).day, 1, "unknown zones use Singapore");
});

test("moment copy: no streaks, crews get asked where to go first", () => {
  assert.match(momentAlert("newyear", 2027, "Thursday lot").body, /Where should Thursday lot go first\?/);
  assert.match(momentAlert("newyear", 2027).title, /Your 2027 starts now/);
  assert.match(momentAlert("hottakes-ready", 2026).body, /restaurants, cafés and bars/);
  for (const id of ["hottakes-ready", "hottakes-last", "newyear"] as const) assert.doesNotMatch(JSON.stringify(momentAlert(id, 2026)), /streak|in a row/i);
});

test("the daily email names the number furthest under its bar", () => {
  assert.match(weakest({ d1: 0.5, d7: 0.1, d30: null, k: 0.45 }) ?? "", /^Day 7/);
  assert.match(weakest({ d1: 0.5, d7: 0.4, d30: 0.3, k: 0.1 }) ?? "", /^The invite rate/);
  assert.equal(weakest({ d1: 0.5, d7: 0.4, d30: 0.3, k: 0.9 }), null);
  assert.deepEqual(latestRates([{ week: "a", size: 4, d1: 0.5, d7: 0.25, d30: null }, { week: "b", size: 3, d1: 0.66, d7: null, d30: null }]), { d1: 0.66, d7: 0.25, d30: null });
  const m = composeDaily({ day: "2026-12-20", users: 120, newUsers: 9, dau: 30, wau: 60, mau: 90, visits: 800, newVisits: 40, friendships: 70, bySource: { invite: 5, appstore: 4 } }, { d1: 0.5, d7: 0.2, d30: null }, 0.6, []);
  assert.match(m.subject, /9 new, 30 active/);
  assert.match(m.text, /invite 5, appstore 4/);
  assert.match(m.text, /Build next: Day 7/);
  assert.doesNotMatch(m.text, /People who log/);
  const n = { day: "2026-12-20", users: 21, newUsers: 0, dau: 3, wau: 9, mau: 20, visits: 110, newVisits: 2, friendships: 15, bySource: {} };
  assert.match(composeDaily(n, { d1: null, d7: null, d30: null }, null, [], { week: 5, ever: 13, again: 6, people: 21 }).text,
    /5 in the last 7 days\. Of 21 accounts, 13 have logged and 6 logged on a second day/);
});
