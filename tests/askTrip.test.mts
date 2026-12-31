import assert from "node:assert/strict";
import test from "node:test";
import { cleanTrip } from "../server/src/lib/askTrip.ts";
import { TRIPS, tripRight } from "../server/src/askCheck/trip.ts";

const today = "2026-12-31", stop = (city: string, country: string, from = "", to = "", nights = 0) => ({ city, country, from, to, nights });
const trip = (stops: object[], from = "", to = "") => ({ stops, from, to, days: 0, month: "" });

test("the trip that was lost on 31 December", () => {
  const t = cleanTrip(trip([stop("Delhi", "in", "2027-01-02", "2027-01-14"), stop("Mumbai", "IN", "2027-01-14", "2027-01-18")], "2027-01-02", "2027-01-18"), today)!;
  assert.equal(t.stops[0].country, "IN");
  assert.ok(tripRight(TRIPS[0][1], t));
});
test("days that can't be are left out, and the cities stay", () => {
  const past = cleanTrip(trip([stop("Rome", "IT")], "2026-01-02", "2026-01-05"), today)!;
  assert.deepEqual([past.from, past.to, past.stops.length], ["", "", 1]);
  assert.equal(cleanTrip(trip([], "2027-02-31", ""), today)!.from, "");
  const mixed = cleanTrip(trip([stop("Rome", "IT", "2027-03-08", "2027-03-10"), stop("Milan", "IT", "2027-03-01", "2027-03-04")]), today)!;
  assert.deepEqual(mixed.stops.map((s) => s.from), ["", ""]);
  assert.equal(cleanTrip(trip([stop("Atlantis", "")]), today)!.stops.length, 0);
  assert.equal(cleanTrip({ stops: "no" }, today), null);
});
