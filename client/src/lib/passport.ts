import type { Category, PassportPlace, VisitEntry } from "../types";

export const categoryLabels = {
  restaurant: "Food",
  coffee: "Coffee",
  bar: "Drinks",
} as const;
export const localDay = () =>
  new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Singapore" }).format(
    new Date(),
  );
export const formatDay = (value: string) =>
  new Intl.DateTimeFormat("en-SG", {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(value.slice(0, 10) + "T12:00:00Z"));

export type Stamp = VisitEntry & { spot: PassportPlace };
export function placeKey(p: PassportPlace) {
  if (p.googlePlaceId) return "google:" + p.googlePlaceId;
  if (p.slug) return "guide:" + p.slug;
  return JSON.stringify(
    [p.category, p.name, p.area ?? ""].map((s) => s.trim().toLocaleLowerCase()),
  );
}

export function tally(values: string[]) {
  const counts = new Map<string, { label: string; count: number }>();
  for (const value of values) {
    const label = value.trim() || "Unspecified";
    const key = label.toLocaleLowerCase();
    const row = counts.get(key) ?? { label, count: 0 };
    row.count++;
    counts.set(key, row);
  }
  return [...counts.values()].sort(
    (a, b) => b.count - a.count || a.label.localeCompare(b.label),
  );
}

export function passportStats(
  history: Stamp[],
  category: Category | "all",
  year: string,
) {
  const visits = history
    .filter(
      (v) =>
        (category === "all" || v.spot.category === category) &&
        (year === "all" || v.visitDate.startsWith(year + "-")),
    )
    .sort(
      (a, b) =>
        b.visitDate.localeCompare(a.visitDate) ||
        b.createdAt.localeCompare(a.createdAt),
    );
  const places = new Map<string, { place: PassportPlace; visits: number }>();
  for (const { spot } of visits) {
    const key = placeKey(spot);
    const row = places.get(key) ?? { place: spot, visits: 0 };
    row.visits++;
    places.set(key, row);
  }
  const distinct = [...places.values()];
  const restaurants = distinct.filter((r) => r.place.category === "restaurant");
  const breakdown =
    category === "all" || category === "restaurant" ? restaurants : distinct;
  const cuisines = tally(
    breakdown.map((r) => r.place.cuisine || "Unspecified"),
  );
  const areas = tally(
    distinct.flatMap((r) => (r.place.area ? [r.place.area] : [])),
  );
  const repeats = distinct
    .filter((r) => r.visits > 1)
    .sort((a, b) => b.visits - a.visits);
  const rated = visits.flatMap((v) => (v.rating == null ? [] : [v.rating]));
  return {
    visits,
    places: distinct,
    restaurants,
    cuisines,
    denominator: breakdown.length,
    areas,
    repeats,
    average: rated.length
      ? rated.reduce((a, b) => a + b, 0) / rated.length
      : null,
  };
}
