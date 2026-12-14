/**
 * Pure helpers for the public press page (/press). A number only goes public once it is big enough not to
 * undersell Chili; below its floor the tile is left out rather than showing a small number.
 */
export type PressCounts = { people: number; visits: number; cities: number; countries: number; friendships: number; peopleWeekAgo: number };

export const FLOORS = { people: 100, visits: 500, cities: 10, countries: 5, friendships: 50 } as const;

/** 1234 -> "1,234", 12_400 -> "12.4k", 1_250_000 -> "1.25M". Rounds down so the page never overstates. */
export function compact(n: number): string {
  if (n >= 1_000_000) return `${trim(Math.floor(n / 10_000) / 100)}M`;
  if (n >= 10_000) return `${trim(Math.floor(n / 100) / 10)}k`;
  return Math.floor(n).toLocaleString("en-US");
}
const trim = (x: number) => String(x).replace(/\.0+$/, "");

export type Tile = { value: string; label: string };

export function pressTiles(c: PressCounts): Tile[] {
  const out: Tile[] = [];
  if (c.people >= FLOORS.people) out.push({ value: compact(c.people), label: "people on Chili" });
  if (c.visits >= FLOORS.visits) out.push({ value: compact(c.visits), label: "visits logged" });
  if (c.cities >= FLOORS.cities) out.push({ value: compact(c.cities), label: "cities" });
  if (c.countries >= FLOORS.countries) out.push({ value: compact(c.countries), label: "countries" });
  if (c.friendships >= FLOORS.friendships) out.push({ value: compact(c.friendships), label: "friendships made" });
  return out;
}

/** "Up 23% this week", only when it is a real rise on a base worth quoting. */
export function weekGrowth(c: PressCounts): string | null {
  if (c.people < FLOORS.people || c.peopleWeekAgo < 20 || c.people <= c.peopleWeekAgo) return null;
  const pct = Math.floor(((c.people - c.peopleWeekAgo) / c.peopleWeekAgo) * 100);
  return pct >= 5 ? `Up ${pct}% in the last week` : null;
}
