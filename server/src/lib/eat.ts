import { prisma } from "../prisma.js";
import { addDays, sgDay } from "./growthDays.js";
import { cityKey, guideCities, guideFor } from "./guide.js";

/** "Where are we eating?": the page behind the code on the hoodie. Restaurants and cafés only, so it suits anyone who scans. */
export type EatPlace = { name: string; line: string };
const SHOWN = 14;

const byCity = new Map<string, EatPlace[]>();
/** Everyday places first: somebody hungry in a queue wants tonight's dinner, not a table in three months. */
export function eatPlaces(city: string): EatPlace[] {
  const key = cityKey(city);
  const had = byCity.get(key);
  if (had) return had;
  // Names in Latin letters only, because the page is in English and the name is the whole screen.
  const all = guideFor(key).filter((p) => p.kind !== "bar" && /\p{Script=Latin}/u.test(p.name));
  const kinds = (kind: string) => [...all.filter((p) => p.kind === kind && p.everyday), ...all.filter((p) => p.kind === kind && !p.everyday)];
  const food = kinds("restaurant"), coffee = kinds("coffee").slice(0, 3);
  const out = [...food.slice(0, SHOWN - coffee.length), ...coffee].map((p) => ({ name: p.name, line: p.line }));
  if (guideCities().includes(key)) byCity.set(key, out);
  return out;
}

let cities: string[] | null = null;
export const eatCities = () => (cities ??= guideCities().filter((c) => eatPlaces(c).length >= 5).sort());

/** Phones say their time zone without asking for a location. One zone can hold many cities, so the page lets people change it. */
const ZONES: Record<string, string> = { "asia/kolkata": "new delhi", "asia/calcutta": "new delhi", "asia/saigon": "ho chi minh city", "asia/ho_chi_minh": "ho chi minh city" };
export function cityForZone(zone: string): string | null {
  const z = zone.toLowerCase();
  const city = ZONES[z] ?? cityKey((z.split("/").pop() ?? "").replace(/_/g, " "));
  return eatCities().includes(city) ? city : null;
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
