import type { AskFilters } from "./askChili.js";
import { visitDishes } from "./dishes.js";
import type { Lang } from "./pushText.js";
import { tableFor } from "./voteText.js";

/**
 * Ask Chili, "somewhere to go": which visits are about what was asked, and the words to ask Google's crowd with.
 * Pure. `want` is what a place must have (a dish, or a cuisine); moods and budgets only say what we can't vouch for.
 */
export type Want = { label: string; ways: string[] };

const words = (s: string) => ` ${s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().replace(/&/g, " and ").replace(/[^\p{L}\p{N}]+/gu, " ").trim()} `;
const ways = (list: string[]) => [...new Set(list.flatMap((w) => { const k = words(w); return k.trim() ? [k, words(`${w}s`)] : []; }))];

/** The dish they named, or else the cuisine. Null when any good place will do. */
export function wantOf(f: AskFilters): Want | null {
  const named = f.dishes.length ? [...f.dishes, ...f.alsoCalled] : f.cuisines;
  const w = ways(named);
  return w.length ? { label: (f.dishes[0] ?? f.cuisines[0]).trim(), ways: w } : null;
}

export type AskVisit = { customName: string | null; customCuisine: string | null; note: string | null; favoriteItem: string | null; answers: unknown };

/** Had it there: it's in what they ordered or their favourite. A note alone ("no ramen, sadly") proves nothing. */
export function ate(v: AskVisit, want: Want): boolean {
  const a = v.answers && typeof v.answers === "object" && !Array.isArray(v.answers) ? (v.answers as Record<string, unknown>) : {};
  const { dishes, ordered } = visitDishes(a);
  return [...dishes.map((d) => d.name), ordered ?? "", v.favoriteItem ?? ""].map(words).some((s) => want.ways.some((w) => s.includes(w)));
}

/** The place is known for it: its cuisine or its own name says so. */
export function isKind(p: { name: string | null; cuisine?: string | null }, want: Want): boolean {
  const s = [words(p.name ?? ""), words(p.cuisine ?? "")];
  return want.ways.some((w) => s.some((x) => x.includes(w)));
}

export const KIND_OF = { any: null, restaurant: "restaurant", cafe: "coffee", bar: "bar" } as const;

/** One search for the crowd: "best vegan ramen", "best quiet cocktail bar". */
export function crowdQuery(f: AskFilters): { text: string; type?: string } {
  const what = f.dishes[0] ?? (f.cuisines[0] ? `${f.cuisines[0]} ${f.kind === "cafe" ? "cafe" : f.kind === "bar" ? "bar" : "restaurant"}` : f.kind === "bar" ? "bar" : f.kind === "cafe" ? "specialty coffee" : "restaurant");
  const text = ["best", f.price === "cheap" ? "cheap" : "", ...f.diets.slice(0, 2), ...f.vibes.slice(0, 1), what, f.occasion ? `for ${f.occasion}` : ""].filter(Boolean).join(" ");
  // A dish is sold in all sorts of places, so only a plain search is held to one type.
  return { text, ...(f.dishes.length ? {} : { type: f.kind === "bar" ? "bar" : f.kind === "cafe" ? "cafe" : "restaurant" }) };
}

const CHEAP = new Set(["PRICE_LEVEL_FREE", "PRICE_LEVEL_INEXPENSIVE", "PRICE_LEVEL_MODERATE"]);
const SPECIAL = new Set(["PRICE_LEVEL_EXPENSIVE", "PRICE_LEVEL_VERY_EXPENSIVE"]);
/** Whether Google's price fits. True or false when known, null when Google doesn't say. */
export function priceFits(level: string | undefined, price: AskFilters["price"]): boolean | null {
  if (price === "any") return true;
  if (!level) return null;
  return (price === "cheap" ? CHEAP : SPECIAL).has(level);
}

/** What was asked for that no vote speaks to, in their own words, so the phone can say "check with them first". */
export function unproven(f: AskFilters, l: Lang = "en"): string[] {
  return [...f.diets, ...f.vibes, ...(f.party > 4 ? [tableFor(f.party, l)] : [])];
}
