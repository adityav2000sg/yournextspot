import { GUIDE_LISTS, type GuideKind } from "../data/guides.js";
import { GUIDE_ENTRIES, cityKey, guideEntriesFor, type GuideEntry } from "./guide.js";

/**
 * Guide progress: "6 of Asia's 50 Best Bars 2026". Which places on each published list (data/guides.ts) you've
 * logged, and when you first went. Pure (no database) so tests can load it on its own.
 */

export type TickVisit = { customName: string | null; customCategory: string | null; city: string | null; visitDate: Date };

/** One place on one list. */
const entryKey = (e: GuideEntry) => `${e.list.id}|${e.keys[0]}|${cityKey(e.city)}`;
/** One place, whichever lists it's on: what a leaderboard counts. */
const placeKey = (e: GuideEntry) => `${e.keys[0]}|${cityKey(e.city)}`;

export type Tick = { entry: GuideEntry; first: Date };

/** Every list entry you've logged, with the first day you went. */
export function guideTicks(visits: TickVisit[]): Map<string, Tick> {
  const out = new Map<string, Tick>();
  const memo = new Map<string, GuideEntry[]>();
  for (const v of visits) {
    const name = (v.customName ?? "").trim();
    const city = (v.city ?? "").trim();
    if (!name || !city) continue;
    const m = `${name}|${v.customCategory ?? ""}|${city}`;
    let hits = memo.get(m);
    if (!hits) {
      // Local favourites vouch for a pick; they are not a list to finish.
      hits = guideEntriesFor(name, v.customCategory ?? "", city).filter((e) => !e.list.local);
      memo.set(m, hits);
    }
    for (const e of hits) {
      const k = entryKey(e);
      const t = out.get(k);
      if (!t || v.visitDate < t.first) out.set(k, { entry: e, first: v.visitDate });
    }
  }
  return out;
}

/** Distinct guide places you first went to on or after `from` (all of them without `from`). */
export function guidePlacesSince(ticks: Map<string, Tick>, inPeriod: (d: Date) => boolean): number {
  const first = new Map<string, Date>();
  for (const t of ticks.values()) {
    const k = placeKey(t.entry);
    const f = first.get(k);
    if (!f || t.first < f) first.set(k, t.first);
  }
  let n = 0;
  for (const d of first.values()) if (inPeriod(d)) n++;
  return n;
}

const capital = (s: string) => s.replace(/^the /, "The ");

type ListFacts = { total: number; keys: Set<string>; cities: Map<string, { name: string; n: number }> };
const FACTS = new Map<string, ListFacts>();
for (const e of GUIDE_ENTRIES) {
  let f = FACTS.get(e.list.id);
  if (!f) FACTS.set(e.list.id, (f = { total: 0, keys: new Set(), cities: new Map() }));
  const k = entryKey(e);
  if (f.keys.has(k)) continue;
  f.keys.add(k);
  f.total++;
  const c = cityKey(e.city);
  const row = f.cities.get(c) ?? { name: e.city, n: 0 };
  row.n++;
  f.cities.set(c, row);
}

export type GuideBook = {
  id: string; title: string; kind: GuideKind; year: number; url: string;
  total: number; been: number;
  /** The cities it covers, most places first (at most 3), and how many cities in all. */
  cities: string[]; cityCount: number;
  /** It names places in a city you've logged in. */
  yours: boolean;
  /** Your latest first-time visit to a place on it (ISO), or null. */
  lastTick: string | null;
};

function book(id: string, ticks: Tick[], yourCities: Set<string>): GuideBook | null {
  const list = GUIDE_LISTS.find((l) => l.id === id);
  const facts = FACTS.get(id);
  if (!list || !facts) return null;
  const cities = [...facts.cities.entries()].sort((a, b) => b[1].n - a[1].n);
  let last: Date | null = null;
  for (const t of ticks) if (!last || t.first > last) last = t.first;
  return {
    id, title: capital(list.label), kind: list.kind, year: list.year, url: list.url,
    total: facts.total, been: ticks.length,
    cities: cities.slice(0, 3).map(([, c]) => c.name), cityCount: cities.length,
    yours: cities.some(([k]) => yourCities.has(k)),
    lastTick: last ? last.toISOString() : null,
  };
}

/** Every list, the ones you've started first, then the ones in your cities, then the strongest. */
export function guideBooks(visits: TickVisit[]): GuideBook[] {
  const ticks = [...guideTicks(visits).values()];
  const yourCities = new Set(visits.map((v) => (v.city ? cityKey(v.city) : "")).filter(Boolean));
  const weight = new Map(GUIDE_LISTS.map((l) => [l.id, l.weight]));
  return GUIDE_LISTS
    .filter((l) => !l.local)
    .map((l) => book(l.id, ticks.filter((t) => t.entry.list.id === l.id), yourCities))
    .filter((b): b is GuideBook => b !== null)
    .sort((a, b) => b.been - a.been || Number(b.yours) - Number(a.yours) || (weight.get(b.id) ?? 0) - (weight.get(a.id) ?? 0));
}

export type GuideRow = { name: string; city: string; rank: number | null; kind: GuideKind; been: boolean; firstAt: string | null };

/** One list in full: every place on it, in list order, with the ones you've been to marked. */
export function guideBook(id: string, visits: TickVisit[]): { book: GuideBook; places: GuideRow[] } | null {
  const ticks = [...guideTicks(visits).values()].filter((t) => t.entry.list.id === id);
  const yourCities = new Set(visits.map((v) => (v.city ? cityKey(v.city) : "")).filter(Boolean));
  const b = book(id, ticks, yourCities);
  if (!b) return null;
  const got = new Map(ticks.map((t) => [entryKey(t.entry), t.first]));
  const seen = new Set<string>();
  const places: GuideRow[] = [];
  for (const e of GUIDE_ENTRIES) {
    if (e.list.id !== id) continue;
    const k = entryKey(e);
    if (seen.has(k)) continue;
    seen.add(k);
    const first = got.get(k);
    places.push({ name: e.name, city: e.city, rank: e.rank ?? null, kind: e.kind, been: Boolean(first), firstAt: first ? first.toISOString() : null });
  }
  places.sort((a, b) => (a.rank ?? 9999) - (b.rank ?? 9999) || a.city.localeCompare(b.city) || a.name.localeCompare(b.name));
  return { book: b, places };
}
