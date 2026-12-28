/**
 * Plans (Chili Pro): the pure parts, so tests can load them without a database. What everyone going said is added up
 * into one "table", and /recs/rank weighs places against the table instead of one person.
 */
export type Voice = { diet: string[]; up: string[]; skip: string[]; budget: number };
export type Table = Voice;

export const MAX_VOICES = 12;
export const PLAN_KINDS = ["restaurant", "coffee", "bar"] as const;
export type PlanKind = (typeof PLAN_KINDS)[number];

/** What the web page offers to tap. The app may send others (it has longer lists). */
export const CHOICES: Record<PlanKind, string[]> = {
  restaurant: ["Italian", "Japanese", "Indian", "Chinese", "Thai", "Korean", "Mexican", "Middle Eastern", "Mediterranean", "Seafood", "Steak", "Burgers"],
  coffee: ["Specialty coffee", "Brunch", "Pastries", "Matcha", "Dessert"],
  bar: ["Cocktails", "Wine", "Beer", "Sake", "Live music"],
};

const low = (s: string) => s.trim().toLowerCase();

/** Everyone at once: every diet, the lowest budget anyone named, and cuisines most wanted first. A "rather skip" beats an "up for". */
export function tableOf(voices: Voice[], budget = 0): Table {
  const count = new Map<string, { name: string; n: number }>();
  for (const v of voices) for (const c of new Map([...v.up].reverse().map((x) => [low(x), x])).values()) {
    const e = count.get(low(c)) ?? { name: c, n: 0 };
    e.n++;
    count.set(low(c), e);
  }
  const skip = new Map(voices.flatMap((v) => v.skip).map((x) => [low(x), x]));
  const budgets = [budget, ...voices.map((v) => v.budget)].filter((b) => b > 0);
  return {
    diet: [...new Set(voices.flatMap((v) => v.diet))],
    up: [...count.entries()].filter(([k]) => !skip.has(k)).sort((a, b) => b[1].n - a[1].n).map(([, e]) => e.name).slice(0, 12),
    skip: [...skip.values()].slice(0, 24),
    budget: budgets.length ? Math.min(...budgets) : 0,
  };
}

const GOOGLE_PRICE: Record<string, number> = {
  PRICE_LEVEL_INEXPENSIVE: 1, PRICE_LEVEL_MODERATE: 2, PRICE_LEVEL_EXPENSIVE: 3, PRICE_LEVEL_VERY_EXPENSIVE: 4,
};

/** Words that mean the same thing on a sign or in a cuisine field. */
const ALSO: Record<string, string[]> = {
  "middle eastern": ["middle eastern", "lebanese", "arab", "persian", "turkish", "syrian", "emirati", "yemeni", "palestinian"],
  japanese: ["japanese", "sushi", "ramen", "izakaya", "yakitori", "omakase", "udon", "soba", "tempura", "yakiniku"],
  italian: ["italian", "pizza", "pizzeria", "pasta", "trattoria", "osteria"],
  chinese: ["chinese", "cantonese", "sichuan", "szechuan", "dim sum", "hot pot", "hotpot", "dumpling"],
  mexican: ["mexican", "taco", "taqueria"],
  mediterranean: ["mediterranean", "greek", "spanish", "tapas"],
  korean: ["korean", "bibimbap"],
  seafood: ["seafood", "fish", "oyster", "crab", "lobster"],
  steak: ["steak", "steakhouse", "grill", "churrasc"],
  burgers: ["burger"],
  cocktails: ["cocktail"],
  wine: ["wine"],
  beer: ["beer", "brewery", "taproom", "pub"],
  pastries: ["pastry", "pastries", "bakery", "patisserie", "boulangerie"],
  "specialty coffee": ["specialty", "speciality", "roaster", "roastery", "coffee"],
  dessert: ["dessert", "gelato", "ice cream", "cake"],
};

export function isA(choice: string, cuisine: string, name: string): boolean {
  const text = ` ${low(cuisine)} ${low(name)} `;
  return (ALSO[low(choice)] ?? [low(choice)]).some((w) => w.length > 2 && new RegExp(`(^|[^\\p{L}])${w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(e?s)?($|[^\\p{L}])`, "u").test(text));
}

/**
 * How a place sits with the whole table, as a score nudge; -Infinity when someone said no to it: a cuisine they'd
 * rather skip, a price known to be above the lowest budget, or a clear clash with a diet (`diet` is recs.ts dietFit).
 */
export function tableFit(t: Table, p: { kind: string; cuisine: string; name: string; price?: number; googlePrice?: string }, diet: number): number {
  if (t.skip.some((c) => isA(c, p.cuisine, p.name))) return -Infinity;
  const price = GOOGLE_PRICE[p.googlePrice ?? ""] ?? (p.price || 0);
  if (t.budget && price > t.budget) return -Infinity;
  if (diet <= -2) return -Infinity;
  const at = t.up.findIndex((c) => isA(c, p.cuisine, p.name));
  return diet * 1.5 + (at < 0 ? 0 : at === 0 ? 3 : 2);
}

/** What to ask the area search for: "best Thai restaurant", "best wine bar", "best matcha cafe". */
export function tableQuery(choice: string, want: string): { text: string; type?: string } | null {
  const c = choice.trim().replace(/[^\p{L}\p{N} '&-]/gu, "").slice(0, 40);
  if (!c) return null;
  if (want === "coffee") return { text: `best ${c} cafe`, type: "cafe" };
  if (want === "bar") return { text: `best ${c} bar`, type: "bar" };
  return { text: `best ${c} restaurant`, type: "restaurant" };
}
