import assert from "node:assert/strict";
import test from "node:test";
import { guideBook, guideBooks, guideTicks, guidePlacesSince } from "../server/src/lib/guideProgress.ts";
import { boardRow, inPeriod, ranks, type BoardVisit } from "../server/src/lib/leaderboard.ts";
import { pickTogether, type TogetherPerson } from "../server/src/lib/together.ts";
import { guestLinkExpired, GUEST_LINK_MS } from "../server/src/lib/outings.ts";

const day = (s: string) => new Date(`${s}T12:00:00Z`);
const v = (name: string, kind: string, city: string, date: string, extra: Partial<BoardVisit> = {}): BoardVisit => ({
  customName: name, customCategory: kind, city, visitDate: day(date), applePlaceId: null, ...extra,
});

test("guide progress counts each list a place is on, with the first day you went", () => {
  const visits = [v("Jigger & Pony", "bar", "Singapore", "2026-03-01"), v("Jigger & Pony", "bar", "Singapore", "2026-01-05"), v("Burnt Ends", "restaurant", "Singapore", "2026-02-02")];
  const ticks = guideTicks(visits);
  const lists = new Set([...ticks.values()].map((t) => t.entry.list.id));
  assert.ok(lists.has("asia-bars-2026"));
  assert.ok(lists.has("world-bars-2026"));
  assert.ok(lists.has("michelin-sg-2026"));
  const asia = [...ticks.values()].find((t) => t.entry.list.id === "asia-bars-2026")!;
  assert.equal(asia.first.toISOString().slice(0, 10), "2026-01-05");
});

test("a place logged in another city doesn't tick a list", () => {
  assert.equal(guideTicks([v("Jigger & Pony", "bar", "London", "2026-03-01")]).size, 0);
});

test("guide books put the ones you've started first and say how far you are", () => {
  const books = guideBooks([v("Jigger & Pony", "bar", "Singapore", "2026-03-01"), v("Nutmeg & Clove", "bar", "Singapore", "2026-03-02")]);
  assert.equal(books[0].been >= books[1].been, true);
  const asia = books.find((b) => b.id === "asia-bars-2026")!;
  assert.equal(asia.been, 2);
  assert.equal(asia.total, 50);
  assert.equal(asia.yours, true);
  assert.equal(asia.title, "Asia's 50 Best Bars 2026");
  const michelin = books.find((b) => b.id === "michelin-sg-2026")!;
  assert.equal(michelin.title.startsWith("The MICHELIN"), true);
});

test("one guide in full is in list order with your places marked", () => {
  const out = guideBook("asia-bars-2026", [v("Jigger & Pony", "bar", "Singapore", "2026-03-01")])!;
  assert.equal(out.places[0].rank, 1);
  const jp = out.places.find((p) => p.name === "Jigger & Pony")!;
  assert.equal(jp.been, true);
  assert.equal(out.places.filter((p) => p.been).length, 1);
  assert.equal(guideBook("nope", []), null);
});

test("a guide place counts once on the leaderboard however many lists name it", () => {
  const ticks = guideTicks([v("Jigger & Pony", "bar", "Singapore", "2026-12-03")]);
  assert.ok(ticks.size >= 2);
  assert.equal(guidePlacesSince(ticks, () => true), 1);
});

test("this month means the viewer's month, in their zone", () => {
  const now = new Date("2026-12-14T03:00:00Z");
  const sg = inPeriod("month", now, "Asia/Singapore");
  // 30 Nov 17:00 UTC is already 1 Dec in Singapore.
  assert.equal(sg(new Date("2026-11-30T17:00:00Z")), true);
  assert.equal(inPeriod("month", now, "UTC")(new Date("2026-11-30T17:00:00Z")), false);
  assert.equal(inPeriod("year", now, "UTC")(day("2026-01-02")), true);
  assert.equal(inPeriod("all", now, "UTC")(day("2001-01-02")), true);
});

test("new spots are places first logged this month; going back doesn't count", () => {
  const within = inPeriod("month", new Date("2026-12-14T03:00:00Z"), "UTC");
  const row = boardRow("a", [
    v("Burnt Ends", "restaurant", "Singapore", "2026-11-02"),
    v("Burnt Ends", "restaurant", "Singapore", "2026-12-02"),
    v("Candlenut", "restaurant", "Singapore", "2026-12-05"),
    v("Dishoom", "restaurant", "London", "2026-12-09"),
  ], within);
  assert.equal(row.newSpots, 2);
  assert.equal(row.visits, 3);
  assert.equal(row.cities, 2);
  assert.equal(row.guidePlaces, 1);  // Candlenut; Burnt Ends was first logged in November
});

test("equal counts share a place, and nobody with nothing is ranked", () => {
  const rows = [
    { userId: "a", newSpots: 5, visits: 0, cities: 1, guidePlaces: 0 },
    { userId: "b", newSpots: 5, visits: 0, cities: 2, guidePlaces: 0 },
    { userId: "c", newSpots: 2, visits: 0, cities: 0, guidePlaces: 0 },
    { userId: "d", newSpots: 0, visits: 0, cities: 0, guidePlaces: 0 },
  ];
  const r = ranks(rows, "newSpots");
  assert.equal(r.get("a"), 1);
  assert.equal(r.get("b"), 1);
  assert.equal(r.get("c"), 3);
  assert.equal(r.has("d"), false);
});

const place = (name: string, extra: Record<string, unknown> = {}) => ({ key: name, name, experience: "restaurant", city: "Singapore", lat: 1.28, lng: 103.84, ...extra });
const person = (id: string, name: string, visits: [string, number][] = [], saves: string[] = []): TogetherPerson => ({
  id, name,
  visits: visits.map(([n, verdict]) => ({ place: place(n), verdict, visitDate: day("2026-11-01") })),
  saves: saves.map((n) => place(n)),
});

test("Where should we go: wanted by more of you comes first, and anywhere someone hated is out", () => {
  const people = [
    person("me", "Aditya Vaidya", [["Candlenut", 5]], ["Burnt Ends", "Meta"]),
    person("p", "Priya Shah", [["Meta", 1]], ["Burnt Ends"]),
    person("a", "Arjun", [], ["Burnt Ends"]),
  ];
  const picks = pickTogether(people, "me");
  assert.equal(picks[0].place.name, "Burnt Ends");
  assert.equal(picks[0].why, "All of you want to try it. None of you have been.");
  assert.equal(picks.some((p) => p.place.name === "Meta"), false);
  const candlenut = picks.find((p) => p.place.name === "Candlenut")!;
  assert.equal(candlenut.why, "You're obsessed with it.");
});

test("Where should we go: names read naturally for two people", () => {
  const picks = pickTogether([person("me", "Aditya", [], ["Odette"]), person("p", "Priya Shah", [["Odette", 4]], [])], "me");
  assert.equal(picks[0].why, "You want to try it. Priya would go back.");
  const both = pickTogether([person("me", "Aditya", [], ["Odette"]), person("p", "Priya", [], ["Odette"])], "me");
  assert.equal(both[0].why, "You both want to try it. None of you have been.");
});

test("Where should we go keeps to the kind and the distance asked for", () => {
  const far = { ...person("p", "Priya", [], []), saves: [place("Far Away", { lat: 1.45, lng: 103.84 }), place("Bar Thing", { experience: "bar" })] };
  const picks = pickTogether([person("me", "Aditya"), far], "me", { here: { lat: 1.28, lng: 103.84 }, radiusKm: 5, kind: "restaurant" });
  assert.equal(picks.length, 0);
});

test("a guest link runs out after 60 days", () => {
  const now = Date.now();
  assert.equal(guestLinkExpired({ createdAt: new Date(now - GUEST_LINK_MS + 60_000) }, now), false);
  assert.equal(guestLinkExpired({ createdAt: new Date(now - GUEST_LINK_MS - 60_000) }, now), true);
});

test("North America's lists tick places in New York, DC and Mexico City however Apple names the city", () => {
  const visits = [
    v("Sip & Guzzle", "bar", "New York City", "2026-12-01"),
    v("Albi", "restaurant", "Washington", "2026-12-02"),
    v("Tlecan", "bar", "Cuauhtémoc", "2026-12-03"),
    v("Smyth", "restaurant", "Chicago", "2026-12-04"),
  ];
  const books = guideBooks(visits);
  assert.equal(books.find((b) => b.id === "na-bars-2026")!.been, 2);
  assert.equal(books.find((b) => b.id === "na-restaurants-2026")!.been, 2);
  assert.equal(books.find((b) => b.id === "na-restaurants-2026")!.total, 50);
  assert.equal(books.find((b) => b.id === "na-bars-51-2026")!.total, 50);
});
