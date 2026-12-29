import { HOME_DISHES } from "../data/homeDishes.js";
import { visitDishes } from "./dishes.js";

/**
 * The dishes someone keeps ordering and loving, for one country: "You've loved tiramisu 5 of the 6 times you had it".
 * Pure, and read only from the person's own visits. A dish has to be from the country they're going to (HOME_DISHES),
 * and loved on three separate visits, so one good night isn't a taste.
 */
export type LovedDish = { dish: string; loved: number; times: number };
export type DishVisit = { verdict: number | null; answers: unknown; favoriteItem?: string | null };

const LOVED = 4;
export const MIN_LOVED = 3;

const words = (s: string) => ` ${s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/&/g, " and ").replace(/[^\p{L}\p{N}]+/gu, " ").trim()} `;

const HOME = new Map<string, { name: string; ways: string[] }[]>(
  HOME_DISHES.trim().split("\n").map((row) => {
    const [country, list] = row.split("|");
    return [country, list.split(",").map((d) => { const ways = d.split("/"); return { name: ways[0], ways: ways.flatMap((w) => [words(w), words(`${w}s`)]) }; })];
  }),
);

/** Whether the words someone typed name this dish: "Matcha tiramisù" is a tiramisu, "phone" isn't pho. */
function names(typed: string, ways: string[]) { return ways.some((w) => typed.includes(w)); }

/** Everything they had on one visit, as one line to look dishes up in. */
function typedOn(v: DishVisit): string {
  const a = v.answers && typeof v.answers === "object" && !Array.isArray(v.answers) ? (v.answers as Record<string, unknown>) : {};
  const { dishes, ordered } = visitDishes(a);
  // Joined with a word no dish has, so the end of one dish never runs into the start of the next.
  return [...dishes.map((d) => d.name), ordered ?? "", v.favoriteItem ?? ""].filter(Boolean).map(words).join("|");
}

export function lovedDishes(visits: DishVisit[], country: string): LovedDish[] {
  const home = HOME.get(country.toUpperCase());
  if (!home) return [];
  const had = visits.filter((v) => v.verdict != null).map((v) => ({ typed: typedOn(v), loved: v.verdict! >= LOVED })).filter((v) => v.typed);
  return home.map(({ name, ways }) => {
    const on = had.filter((v) => names(v.typed, ways));
    return { dish: name, times: on.length, loved: on.filter((v) => v.loved).length };
  })
    // Loved three times, and more often than not: a dish they order everywhere and mostly shrug at isn't a favourite.
    .filter((d) => d.loved >= MIN_LOVED && d.loved * 2 > d.times)
    .sort((a, b) => b.loved - a.loved || a.times - b.times || a.dish.localeCompare(b.dish));
}

/** Whether a visit had this dish, by any of its spellings. */
export function hadDish(v: DishVisit, dish: string, country: string): boolean {
  const d = HOME.get(country.toUpperCase())?.find((h) => h.name === dish);
  return !!d && names(typedOn(v), d.ways);
}
