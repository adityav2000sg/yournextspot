/**
 * "Download my spots": everything a person has put into Chili, as JSON (complete) and CSV (one row per visit,
 * for a spreadsheet). Self-contained (no database) so it can be tested on its own.
 */

export const VERDICT_WORDS: Record<number, string> = { 1: "Never again", 2: "Meh", 3: "Solid", 4: "Would go back", 5: "Obsessed" };
const KIND_WORDS: Record<string, string> = { restaurant: "Restaurant", coffee: "Café", bar: "Bar" };

export type ExportVisit = {
  visitDate: Date;
  verdict: number | null;
  rank: number | null;
  moment: string | null;
  vibes: string[];
  withNames: string[];
  note: string | null;
  favoriteItem: string | null;
  customName: string | null;
  customCategory: string | null;
  customCuisine: string | null;
  customArea: string | null;
  city: string | null;
  country: string | null;
  lat: number | null;
  lng: number | null;
  answers?: unknown;
};

export function exportVisit(v: ExportVisit) {
  return {
    date: v.visitDate.toISOString().slice(0, 10),
    place: v.customName ?? "",
    kind: v.customCategory ? KIND_WORDS[v.customCategory] ?? v.customCategory : "",
    cuisine: v.customCuisine ?? "",
    area: v.customArea ?? "",
    city: v.city ?? "",
    country: v.country ?? "",
    verdict: v.verdict ? VERDICT_WORDS[v.verdict] ?? "" : "",
    rank: v.rank ?? null,
    when: v.moment ?? "",
    vibes: v.vibes,
    with: v.withNames,
    had: v.favoriteItem ?? "",
    note: v.note ?? "",
    lat: v.lat,
    lng: v.lng,
  };
}

/** One CSV cell: quoted when it has a comma, quote or line break; formulas defused so a spreadsheet won't run them. */
export function csvCell(x: unknown): string {
  let s = x == null ? "" : Array.isArray(x) ? x.join("; ") : String(x);
  if (/^[=+\-@\t\r]/.test(s)) s = "'" + s;
  return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

const COLUMNS = ["date", "place", "kind", "cuisine", "area", "city", "country", "verdict", "rank", "when", "vibes", "with", "had", "note", "lat", "lng"] as const;

export function visitsCsv(visits: ExportVisit[]): string {
  const head = ["Date", "Place", "Kind", "Cuisine", "Area", "City", "Country", "Verdict", "Rank", "When", "Vibes", "With", "You had", "Note", "Latitude", "Longitude"];
  const rows = visits.map((v) => { const e = exportVisit(v); return COLUMNS.map((c) => csvCell(e[c])).join(","); });
  // A byte-order mark so Excel reads accents (Café) correctly.
  return "﻿" + [head.join(","), ...rows].join("\r\n") + "\r\n";
}
