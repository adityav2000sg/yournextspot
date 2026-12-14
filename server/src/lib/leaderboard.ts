import { cityKey } from "./guide.js";
import { guidePlacesSince, guideTicks, type TickVisit } from "./guideProgress.js";
import { monthKey, spotKey } from "./friendStats.js";

/**
 * Friends' leaderboards: who found the most new spots this month, in the most cities, ticking off the most guide
 * places. Counts only, never which places. No streaks. Pure (no database) so tests can load it on its own.
 */

export type Period = "month" | "year" | "all";
export type BoardVisit = TickVisit & { applePlaceId: string | null; customArea?: string | null };
export type BoardRow = { userId: string; newSpots: number; visits: number; cities: number; guidePlaces: number };
export const METRICS = ["newSpots", "cities", "guidePlaces", "visits"] as const;
export type Metric = (typeof METRICS)[number];

/** Whether a day falls in the current month or year (in the viewer's zone), or always for all time. */
export function inPeriod(period: Period, now: Date, timeZone: string): (d: Date) => boolean {
  if (period === "all") return () => true;
  const len = period === "month" ? 7 : 4;
  const current = monthKey(now, timeZone).slice(0, len);
  return (d) => monthKey(d, timeZone).slice(0, len) === current;
}

export function boardRow(userId: string, visits: BoardVisit[], within: (d: Date) => boolean): BoardRow {
  // A new spot is one whose first-ever visit is in the period (one brand per city, as the app counts spots).
  const first = new Map<string, Date>();
  for (const v of visits) {
    const k = spotKey(v);
    const f = first.get(k);
    if (!f || v.visitDate < f) first.set(k, v.visitDate);
  }
  let newSpots = 0;
  for (const d of first.values()) if (within(d)) newSpots++;
  const recent = visits.filter((v) => within(v.visitDate));
  const cities = new Set(recent.map((v) => (v.city ? cityKey(v.city) : "")).filter(Boolean)).size;
  return { userId, newSpots, visits: recent.length, cities, guidePlaces: guidePlacesSince(guideTicks(visits), within) };
}

/** Standard competition ranking (1, 1, 3): equal counts share a place. Nobody with 0 is ranked. */
export function ranks(rows: BoardRow[], metric: Metric): Map<string, number> {
  const sorted = [...rows].filter((r) => r[metric] > 0).sort((a, b) => b[metric] - a[metric]);
  const out = new Map<string, number>();
  sorted.forEach((r, i) => out.set(r.userId, i > 0 && sorted[i - 1][metric] === r[metric] ? out.get(sorted[i - 1].userId)! : i + 1));
  return out;
}
