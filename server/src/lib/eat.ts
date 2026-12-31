import { prisma } from "../prisma.js";
import { addDays, sgDay } from "./growthDays.js";
import { cityKey, guideCities, guideFor } from "./guide.js";

/**
 * The page behind the codes on the two hoodies, "The best coffee I've had is at" and "The best food I've had is at".
 * Coffee needs a real list of cafés, so a city without one gets food. Never bars, so it suits anyone who scans.
 */
export type EatPlace = { name: string; line: string };
export type EatKind = "coffee" | "food";
export type EatCity = { kind: EatKind; places: EatPlace[] };
const SHOWN = 14, CAFES = 3, TABLES = 5;

const byCity = new Map<string, EatCity>();
export function eatCity(city: string, want: EatKind = "coffee"): EatCity {
  const key = cityKey(city), id = `${want}|${key}`;
  const had = byCity.get(id);
  if (had) return had;
  // Names in Latin letters only, because the page is in English and the name is the whole screen.
  const all = guideFor(key).filter((p) => /\p{Script=Latin}/u.test(p.name));
  // The strongest vote first for coffee, because the hoodie says "best". Everyday tables first for food: somebody hungry
  // wants tonight's dinner, not a table in three months.
  const coffee = all.filter((p) => p.kind === "coffee"), food = all.filter((p) => p.kind === "restaurant");
  const kind: EatKind = want === "coffee" ? (coffee.length >= CAFES ? "coffee" : "food") : food.length >= TABLES ? "food" : "coffee";
  const picked = kind === "coffee" ? coffee : [...food.filter((p) => p.everyday), ...food.filter((p) => !p.everyday)];
  const out = { kind, places: picked.slice(0, SHOWN).map((p) => ({ name: p.name, line: p.line })) };
  if (guideCities().includes(key)) byCity.set(id, out);
  return out;
}

let cities: string[] | null = null;
export const eatCities = () => (cities ??= guideCities().filter((c) => { const e = eatCity(c); return e.places.length >= (e.kind === "coffee" ? CAFES : TABLES); }).sort());

/**
 * Phones say their time zone without asking for a location. Some zones hold several big cities (all of India is one), and
 * naming the wrong one would make the hoodie wrong, so there the page asks which city it is.
 */
const SHARED: Record<string, string[]> = {
  "asia/kolkata": ["new delhi", "mumbai", "bengaluru"],
  "america/new_york": ["new york", "miami", "washington dc"],
  "america/los_angeles": ["los angeles", "san francisco"],
};
const ZONES: Record<string, string> = { "asia/calcutta": "asia/kolkata", "us/eastern": "america/new_york", "us/pacific": "america/los_angeles", "asia/saigon": "asia/ho_chi_minh" };
const NAMED: Record<string, string> = { "asia/ho_chi_minh": "ho chi minh city" };
export function citiesForZone(zone: string): string[] {
  const low = zone.toLowerCase(), z = ZONES[low] ?? low;
  return (SHARED[z] ?? [NAMED[z] ?? cityKey((z.split("/").pop() ?? "").replace(/_/g, " "))]).filter((c) => eatCities().includes(c));
}

/** Where someone came from. Each has its own App Store campaign, so downloads can be told apart too. */
export const EAT_FROM = { h: "hoodie", s: "shared", w: "web" } as const;
export type EatFrom = keyof typeof EAT_FROM;
export const eatFrom = (v: unknown): EatFrom => (v === "h" || v === "s" ? v : "w");
export const EAT_STEPS = ["scan", "people", "another", "share", "maps", "store"] as const;
export type EatStep = (typeof EAT_STEPS)[number];

/** A daily count, never who: it shares the first open's table, under flows named "eat-...". */
export async function countEat(from: EatFrom, steps: EatStep[], day = sgDay()) {
  const flow = `eat-${EAT_FROM[from]}`;
  await prisma.setupStepDay.createMany({ data: steps.map((step) => ({ day, flow, step })), skipDuplicates: true });
  await prisma.setupStepDay.updateMany({ where: { day, flow, step: { in: steps } }, data: { count: { increment: 1 } } });
}

/** `scan` is every open, `people` one per connection a day, `store` went on to the App Store. */
export async function eatNumbers(days = 30, today = sgDay()): Promise<Record<string, Partial<Record<EatStep, number>>>> {
  const rows = await prisma.setupStepDay.groupBy({ by: ["flow", "step"], where: { flow: { startsWith: "eat-" }, day: { gt: addDays(today, -days), lte: today } }, _sum: { count: true } });
  const out: Record<string, Partial<Record<EatStep, number>>> = {};
  for (const r of rows) (out[r.flow.slice(4)] ??= {})[r.step as EatStep] = r._sum.count ?? 0;
  return out;
}

/** One line for the daily email, or nothing before the first scan. */
export function eatLine(n: Awaited<ReturnType<typeof eatNumbers>>): string {
  const h = n.hoodie;
  return h?.scan ? `Hoodie yesterday: ${h.scan} scan${h.scan === 1 ? "" : "s"}, ${h.people ?? 0} different people, ${h.store ?? 0} went to the App Store.` : "";
}
