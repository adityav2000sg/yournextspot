/**
 * Numbers for a friend's profile and the friends list: how many places they've been, where, what they love.
 * Pure (no database) so tests can load it on its own.
 *
 * Spot counts follow the app: one brand per city (spotKey). Favourites and best places still group by venue
 * (placeKey): the same Apple place ID, or, without one, the same name in the same city.
 */

export type StatVisit = {
  id: string;
  applePlaceId: string | null;
  googlePlaceId: string | null;
  customName: string | null;
  customCategory: string | null;
  customCuisine: string | null;
  customArea: string | null;
  city: string | null;
  country: string | null;
  lat: number | null;
  lng: number | null;
  verdict: number | null;
  visitDate: Date;
};

type Keyed = Pick<StatVisit, "applePlaceId" | "customName" | "city"> & { customArea?: string | null };

const norm = (s: string | null | undefined) => (s ?? "").trim().toLowerCase();

export function placeKey(v: Keyed): string {
  return v.applePlaceId ? `id:${v.applePlaceId}` : `name:${norm(v.customName)}|${norm(v.city)}`;
}

/**
 * The brand, as the app's Outlet.brandName has it: the name without branch suffixes ("@ Amoy St", "(Outram)",
 * " - Tanjong Pagar"), a leading "the", punctuation or case.
 */
export function brandName(name: string | null | undefined): string {
  let n = (name ?? "").toLowerCase();
  for (const sep of [" @ ", "@", " - ", " – ", " — ", " | "]) {
    const i = n.indexOf(sep);
    if (i > 0) n = n.slice(0, i);
  }
  n = n.replace(/\s*\([^)]*\)\s*/g, " ");
  if (n.startsWith("the ")) n = n.slice(4);
  n = n.replace(/[^\p{L}\p{M}\p{N} ]/gu, "");
  return n.split(" ").filter(Boolean).join(" ");
}

/**
 * A spot, counted the way the app counts its own: one brand per city (the app's Outlet.key), so two outlets, or
 * the same place logged once with an Apple ID and once without, are one spot on a friend's screen too.
 */
export function spotKey(v: Keyed): string {
  const brand = brandName(v.customName);
  if (!brand) return placeKey(v);
  const city = norm(v.city) || norm(v.customArea) || "elsewhere";
  return `spot:${city}|${brand}`;
}

export function distinctPlaces(vs: Keyed[]): number {
  return new Set(vs.map(spotKey)).size;
}

/** The place as the app reads it everywhere (same shape as a visit's `place` in /visits and /feed). */
export function visitPlace(v: StatVisit) {
  return {
    key: v.applePlaceId ?? v.googlePlaceId ?? v.customName ?? v.id,
    name: v.customName,
    experience: v.customCategory,
    cuisine: v.customCuisine,
    area: v.customArea,
    city: v.city,
    country: v.country,
    lat: v.lat,
    lng: v.lng,
    applePlaceId: v.applePlaceId,
  };
}

/** The IANA zone if this server knows it, else UTC. */
export function safeTimeZone(tz: unknown): string {
  if (typeof tz !== "string" || !tz || tz.length > 64) return "UTC";
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return tz;
  } catch {
    return "UTC";
  }
}

const monthFormats = new Map<string, Intl.DateTimeFormat>();
/** "2026-12": the calendar month a moment falls in, in a time zone. */
export function monthKey(d: Date, timeZone: string): string {
  if (timeZone === "UTC") return d.toISOString().slice(0, 7);
  let f = monthFormats.get(timeZone);
  if (!f) {
    f = new Intl.DateTimeFormat("en-US", { timeZone, year: "numeric", month: "2-digit" });
    monthFormats.set(timeZone, f);
  }
  const parts = f.formatToParts(d);
  const year = parts.find((p) => p.type === "year")?.value ?? "";
  const month = parts.find((p) => p.type === "month")?.value ?? "";
  return `${year}-${month}`;
}

/** Distinct places with a visit in the current calendar month (in the viewer's zone). */
export function thisMonthPlaces(vs: (Keyed & { visitDate: Date })[], now: Date, timeZone: string): number {
  const month = monthKey(now, timeZone);
  return distinctPlaces(vs.filter((v) => monthKey(v.visitDate, timeZone) === month));
}

/**
 * How far back to fetch visits that could be in this month in any zone: a month is at most 31 days, and zones
 * run from UTC-12 to UTC+14.
 */
export function monthWindow(now: Date) {
  const day = 86_400_000;
  return { gte: new Date(now.getTime() - 33 * day), lte: new Date(now.getTime() + 33 * day) };
}

export type CityRow = { name: string; country: string | null; spots: number };

/** Cities by how many places they've been there, busiest first. Visits with no city are left out. */
export function cityBreakdown(vs: (Keyed & { country: string | null })[]): CityRow[] {
  const cities = new Map<string, { name: string; country: string | null; places: Set<string> }>();
  for (const v of vs) {
    const k = norm(v.city);
    if (!k) continue;
    let c = cities.get(k);
    if (!c) {
      c = { name: (v.city ?? "").trim(), country: null, places: new Set() };
      cities.set(k, c);
    }
    c.country ??= v.country?.trim() || null;
    c.places.add(spotKey(v));
  }
  return [...cities.values()]
    .map((c) => ({ name: c.name, country: c.country, spots: c.places.size }))
    .sort((a, b) => b.spots - a.spots || a.name.localeCompare(b.name));
}

/**
 * Places they rated 5 ("Obsessed") on any visit, the ones they've been to most first (then most recent), at most
 * `max`. Each is represented by its latest visit, for its place details.
 */
export function favouritePlaces<V extends Keyed & { verdict: number | null; visitDate: Date }>(vs: V[], max = 12): V[] {
  const places = new Map<string, { latest: V; visits: number; loved: boolean }>();
  for (const v of vs) {
    const k = placeKey(v);
    const p = places.get(k);
    if (!p) places.set(k, { latest: v, visits: 1, loved: v.verdict === 5 });
    else {
      p.visits++;
      p.loved ||= v.verdict === 5;
      if (v.visitDate.getTime() > p.latest.visitDate.getTime()) p.latest = v;
    }
  }
  return [...places.values()]
    .filter((p) => p.loved)
    .sort((a, b) => b.visits - a.visits || b.latest.visitDate.getTime() - a.latest.visitDate.getTime())
    .slice(0, max)
    .map((p) => p.latest);
}

/**
 * What someone thinks of a place is what they said last: Obsessed in March and Never again in June is Never again.
 * Pass every visit with a verdict, not only the good ones.
 *
 * The later of two visits is the app's answer too (Facts.newer): by day, then by meal (dinner is after lunch, whichever
 * was written down first; no meal comes first), then by the time, then by which was logged last.
 */
export type Said = { visitDate: Date; createdAt: Date; moment: string | null; customCategory: string | null; answers: unknown };
/** What a query has to ask for to settle that. */
export const saidSelect = { visitDate: true, createdAt: true, moment: true, customCategory: true, answers: true } as const;
/** For a query with a limit: the order it's cut in. */
export const latestFirst = [{ visitDate: "desc" as const }, { createdAt: "desc" as const }];

const MEALS = ["Breakfast", "Brunch", "Lunch", "Afternoon", "Dinner", "Late night"];
const HOURS = ["Early morning", "Morning", "Midday", "Afternoon", "Evening", "Late night"];
/** The day it was where they were, which the app keeps in the answers. */
function dayOf(v: Said): string {
  const day = v.answers && typeof v.answers === "object" ? (v.answers as Record<string, unknown>)._day : null;
  return typeof day === "string" && /^\d{4}-\d{2}-\d{2}/.test(day) ? day.slice(0, 10) : v.visitDate.toISOString().slice(0, 10);
}
export function newestFirst<V extends Said>(vs: V[]): V[] {
  const at = vs.map((v) => ({ v, day: dayOf(v), slot: (v.customCategory === "restaurant" ? MEALS : HOURS).indexOf(v.moment ?? "") }));
  at.sort((a, b) => (a.day !== b.day ? (a.day < b.day ? 1 : -1) : b.slot - a.slot
    || b.v.visitDate.getTime() - a.v.visitDate.getTime() || b.v.createdAt.getTime() - a.v.createdAt.getTime()));
  return at.map((x) => x.v);
}

/** The latest visit for each key. */
export function latestPer<V extends Said>(vs: V[], key: (v: V) => string): V[] {
  const seen = new Set<string>();
  return newestFirst(vs).filter((v) => (seen.has(key(v)) ? false : (seen.add(key(v)), true)));
}

/** The latest visit to each spot, one per person. */
export function latestPerSpot<V extends Keyed & Said & { userId?: string }>(vs: V[]): V[] {
  return latestPer(vs, (v) => `${v.userId ?? ""}|${spotKey(v)}`);
}

/** The visits someone loved, at spots they still love: a spot they've gone off isn't a recommendation any more. */
export function stillLoved<V extends Keyed & Said & { userId?: string; verdict: number | null }>(vs: V[]): V[] {
  const k = (v: V) => `${v.userId ?? ""}|${spotKey(v)}`;
  const off = new Set(latestPerSpot(vs).filter((v) => (v.verdict ?? 0) < 4).map(k));
  return newestFirst(vs).filter((v) => (v.verdict ?? 0) >= 4 && !off.has(k(v)));
}

/**
 * Their best places for the public list: every place whose latest verdict is 4 ("Would go back") or 5 ("Obsessed"),
 * Obsessed first, then the ones they've been to most, then the most recent. Each comes as its latest visit, that
 * visit's verdict and how many times they've been.
 */
export function bestPlaces<V extends Keyed & Said & { verdict: number | null }>(vs: V[], max = 10) {
  const places = new Map<string, { visit: V; visits: number; best: number }>();
  for (const v of newestFirst(vs)) {
    const k = placeKey(v);
    const p = places.get(k);
    if (!p) places.set(k, { visit: v, visits: 1, best: v.verdict ?? 0 });
    else p.visits++;
  }
  return [...places.values()]
    .filter((p) => p.best >= 4)
    .sort((a, b) => b.best - a.best || b.visits - a.visits || b.visit.visitDate.getTime() - a.visit.visitDate.getTime())
    .slice(0, max);
}

export type ProfileStats = { spots: number; visits: number; cities: number; thisMonthSpots: number; since: string | null };

/** The headline numbers. `since` is their first logged visit (ISO), or null with none. */
export function profileStats(vs: (Keyed & { country: string | null; visitDate: Date })[], now: Date, timeZone: string): ProfileStats {
  let first: Date | null = null;
  for (const v of vs) if (!first || v.visitDate.getTime() < first.getTime()) first = v.visitDate;
  return {
    spots: distinctPlaces(vs),
    visits: vs.length,
    cities: cityBreakdown(vs).length,
    thisMonthSpots: thisMonthPlaces(vs, now, timeZone),
    since: first ? first.toISOString() : null,
  };
}
