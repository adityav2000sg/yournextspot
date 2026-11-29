import type { Spot } from "../types";
import type { SpotQuery } from "../api";
import { rankSpotsForPull } from "./decision";
import type { SingaporeTimeContext } from "./timeContext";
import { localDay, type Stamp } from "./passport";

export type Preference = "balanced" | "discover" | "return";
export function recommend(
  pool: Spot[],
  filters: SpotQuery,
  budget: number,
  preference: Preference,
  history: Stamp[],
  time: SingaporeTimeContext,
) {
  const known = new Map<string, Stamp[]>();
  const tastes = new Map<string, Set<string>>();
  for (const visit of history) {
    const p = visit.spot;
    if (p.slug) known.set(p.slug, [...(known.get(p.slug) ?? []), visit]);
    if (
      p.cuisine &&
      visit.wouldReturn !== false &&
      (visit.wouldReturn || (visit.rating ?? 0) >= 8)
    ) {
      const key = p.category + "/" + p.cuisine.toLowerCase();
      const places = tastes.get(key) ?? new Set();
      places.add(p.googlePlaceId ?? p.slug ?? p.name);
      tastes.set(key, places);
    }
  }
  const lastVisit = (visits: Stamp[]) =>
    visits
      .slice()
      .sort(
        (a, b) =>
          b.visitDate.localeCompare(a.visitDate) ||
          b.createdAt.localeCompare(a.createdAt),
      )[0];
  const day = localDay();
  const eligible = pool.filter((p) => {
    if (budget && (!p.price || p.price.length > budget)) return false;
    const past = known.get(p.slug) ?? [];
    if (preference === "discover") return !past.length;
    if (preference === "return") {
      const v = lastVisit(past);
      return (
        !!v &&
        (v.wouldReturn === true ||
          (v.wouldReturn !== false && (v.rating ?? 0) >= 8))
      );
    }
    return true;
  });
  return rankSpotsForPull(eligible, filters, time)
    .map((row) => {
      const p = row.spot;
      const past = known.get(p.slug) ?? [];
      const last = lastVisit(past);
      const affinity =
        tastes.get(p.category + "/" + p.cuisine?.toLowerCase())?.size ?? 0;
      const signals: string[] = [];
      if (affinity && p.cuisine)
        signals.push("You’ve enjoyed " + p.cuisine.toLowerCase() + " before.");
      if (preference === "discover" && history.length)
        signals.push("A new stamp for your passport.");
      if (last?.wouldReturn === true)
        signals.push("You marked this as somewhere you’d return.");
      if (filters.area && filters.area !== "all")
        signals.push("In your chosen neighbourhood.");
      if (budget && p.price)
        signals.push("Within your " + "$".repeat(budget) + " budget.");
      if (!signals.length) signals.push(row.timeFit.reason);
      const seed = Array.from(p.slug + day).reduce(
        (hash, c) => Math.imul(hash ^ c.charCodeAt(0), 16777619),
        2166136261,
      );
      const tieBreak = ((seed >>> 0) / 4294967296) * 0.25;
      const evidence =
        (p.area ? 0.35 : 0) +
        (p.address && p.address !== "Singapore" ? 0.55 : 0) +
        (p.price ? 0.15 : 0);
      const score =
        row.score +
        tieBreak +
        evidence +
        Math.min(2, affinity * 0.8) +
        (last?.wouldReturn === false ? -5 : 0) +
        (last?.rating == null ? 0 : (last.rating - 7) * 0.6);
      return { ...row, score, reason: signals.slice(0, 2).join(" ") };
    })
    .sort(
      (a, b) => b.score - a.score || a.spot.name.localeCompare(b.spot.name),
    );
}
