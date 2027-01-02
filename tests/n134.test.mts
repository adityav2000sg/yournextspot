import assert from "node:assert/strict";
import test from "node:test";
import { momentDue, momentAlert, localParts, favourite, newYearAlert } from "../server/src/lib/seasonal.ts";
import { parseStarred } from "../server/src/lib/dishes.ts";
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

test("moment copy: no streaks", () => {
  assert.match(momentAlert("hottakes-ready", 2026).body, /restaurants, cafés and bars/);
  for (const id of ["hottakes-ready", "hottakes-last"] as const) assert.doesNotMatch(JSON.stringify(momentAlert(id, 2026)), /streak|in a row/i);
});

test("New Year names last year's favourite place, and says nothing to people without one", () => {
  const v = (place: string, verdict: number, day: string, more = {}) => ({ place, key: place, verdict, rank: null, at: new Date(`${day}T12:00:00Z`), who: [], dish: null, ...more });
  const four = [v("A", 5, "2026-02-01"), v("B", 4, "2026-03-01"), v("C", 3, "2026-04-01"), v("D", 1, "2026-05-01")];
  assert.equal(favourite([]), null);
  assert.equal(favourite(four), null, "four places isn't enough");
  assert.equal(favourite([...four, v("A", 5, "2026-06-01")]), null, "and going back to one doesn't make it five");
  assert.equal(favourite(["A", "B", "C", "D", "E", "F"].map((p) => v(p, 3, "2026-02-01"))), null, "none they loved");
  const kinoya = v("Kinoya", 5, "2026-03-14", { rank: 1, who: ["Sara Khan"], dish: "spicy miso" });
  assert.equal(favourite([...four, kinoya])?.place, "Kinoya", "their own ranking settles it between two they're obsessed with");
  assert.equal(favourite([...four, kinoya, v("Kinoya", 2, "2026-08-01")])?.place, "A", "gone off it since");
  assert.deepEqual(newYearAlert("en", 2027, kinoya, "Asia/Dubai"), {
    title: "Your favourite of 2026 was Kinoya", body: "You went in March with Sara and your favourite was the spicy miso. Happy New Year.",
  });
  assert.equal(newYearAlert("en", 2027, v("A", 5, "2026-02-01", { who: ["Sara", "Omar"] })).body, "You went in February. Happy New Year.");
  assert.equal(newYearAlert("es", 2027, kinoya).body, "Fuiste en marzo con Sara. Lo que destacaste: spicy miso. Feliz año nuevo.");
  for (const l of ["en", "es", "pt-BR", "pt-PT", "pl"] as const) assert.match(newYearAlert(l, 2027, kinoya).title, /2026.*Kinoya/);
  assert.equal(parseStarred([{ name: "Rice" }, { name: " Spicy miso ", star: true }]), "Spicy miso");
  assert.equal(parseStarred("nonsense"), null);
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

test("the daily email says how many new people Chili can reach, in one plain line", async () => {
  const { firstWeeksLine } = await import("../server/src/lib/growth.ts");
  assert.equal(firstWeeksLine({ people: 6, alerts: 2, friend: 3, logged: 4 }), "New in the last 14 days (without us): 6. Alerts on: 2. Has a friend: 3. Logged a place: 4.");
  assert.equal(firstWeeksLine({ people: 0, alerts: 0, friend: 0, logged: 0 }), "");
  assert.equal(firstWeeksLine(undefined), "");
});

test("the daily email says what friends did for each other and what came of the alert, and stays quiet when nothing did", async () => {
  const { habitLines } = await import("../server/src/lib/habit.ts");
  assert.equal(habitLines(undefined), "");
  assert.equal(habitLines({ likes: 0, comments: 0, tagged: 0, rated: 0 }), "");
  assert.equal(habitLines({ likes: 0, comments: 0, tagged: 0, rated: 0, asked: { kind: "howWasIt", sent: 0, opened: 0, logged: 0, off: 0 } }), "");
  assert.equal(
    habitLines({ likes: 3, comments: 1, tagged: 4, rated: 2, asked: { kind: "howWasIt", sent: 5, opened: 2, logged: 1, off: 0 } }),
    'Between friends, last 7 days (without us): 3 likes, 1 comments. Tagged on a friend\'s visit: 4, of whom 2 added their own rating.\n"How was it?" alerts, last 7 days (everyone, us included): 5 sent, 2 opened, 1 logged, 0 switched off.',
  );
  assert.match(weakest({ d1: 0.9, d7: 0.9, d30: 0.05, k: 0.9 }) ?? "", /Friends are the lever/);
});
