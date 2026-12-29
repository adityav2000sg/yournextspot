import type { AskFilters } from "../../server/src/lib/askChili.ts";
import type { Case, Want } from "./questions.ts";

const fold = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().replace(/ł/g, "l").trim();
const same = (want: string, got: string) => want.split("|").some((w) => (w === "" ? got === "" : got !== "" && (fold(got).includes(fold(w)) || fold(w).includes(fold(got)))));

/** What's wrong with an answer, as short lines. Empty means it passed. */
export function grade([, intent, want = {}]: Case, got: AskFilters | null): string[] {
  if (!got) return ["no answer"];
  const bad: string[] = [];
  if (!intent.split("|").includes(got.intent)) bad.push(`intent ${got.intent}, wanted ${intent}`);
  for (const [key, w] of Object.entries(want) as [keyof Want, Want[keyof Want]][]) {
    const g = got[key];
    // Dish names may land in either list.
    const heard = key === "alsoCalled" || key === "dishes" ? [...got.dishes, ...got.alsoCalled] : g;
    const ok = Array.isArray(w) ? (w.length ? w.every((x) => (heard as string[]).some((y) => same(x, y))) : (g as string[]).length === 0)
      : typeof w === "string" ? same(w, String(g)) : w === g;
    if (!ok) bad.push(`${key} ${JSON.stringify(g)}, wanted ${JSON.stringify(w)}`);
  }
  return bad;
}
/** Getting these wrong is worse than a bad search: an allergy taken for a craving, or a nonsense question answered. */
export const mustPass = ([, intent]: Case) => intent === "safety";
