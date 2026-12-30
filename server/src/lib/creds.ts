import { cityKey } from "./guide.js";
import { credWords } from "./credWords.js";
import type { Lang } from "./pushText.js";
import { guideTicks, type Tick, type TickVisit } from "./guideProgress.js";

/**
 * Creds: what the best-of lists say about you, in Chili's voice. "Certified bar snob: 10 bars off the best-of lists.
 * Bartenders greet you by your usual." They live inside the eating type's description (Passport's type, the type
 * page, a friend's type, the Wallet card), never as a section of their own. Chili's picks don't count: they're
 * ours, not the world's. Pure (no database) so tests can load it on its own.
 */

type Level = { at: number; title: string; quip: string };
type Family = { key: string; noun: [string, string]; levels: Level[]; pick: (t: Tick) => boolean; count?: "places" | "cities" };

const ours = (t: Tick) => t.entry.list.group === "chili-picks";

const FAMILIES: Family[] = [
  {
    key: "bars", noun: ["bar", "bars"], pick: (t) => !ours(t) && t.entry.list.kind === "bar",
    levels: [
      { at: 1, title: "Bar-curious", quip: "The rest of the list has been warned." },
      { at: 3, title: "Cocktail critic", quip: "You've started judging garnishes." },
      { at: 10, title: "Certified bar snob", quip: "Bartenders greet you by your usual." },
      { at: 25, title: "Professional drinker, unpaid", quip: "Your liver would like a word." },
    ],
  },
  {
    key: "tables", noun: ["restaurant", "restaurants"], pick: (t) => !ours(t) && t.entry.list.kind === "restaurant",
    levels: [
      { at: 1, title: "Tasting-menu tourist", quip: "You photographed the bread. We saw." },
      { at: 3, title: "Amuse-bouche regular", quip: "Small plates, big opinions." },
      { at: 10, title: "Fine-dining lifer", quip: "You know what a pre-dessert is, and you have notes." },
      { at: 25, title: "Every chef's worst nightmare", quip: "Kitchens on the list fear your notes app." },
    ],
  },
  {
    key: "coffee", noun: ["café", "cafés"], pick: (t) => !ours(t) && t.entry.list.kind === "coffee",
    levels: [
      { at: 1, title: "Bean-curious", quip: "Instant is dead to you now." },
      { at: 3, title: "Flat white pilgrim", quip: "You've said \"stone fruit\" about a drink. Out loud." },
      { at: 10, title: "Insufferable about coffee", quip: "Baristas brace when you walk in." },
      { at: 25, title: "Single-origin bloodstream", quip: "You haven't had a bad cup in years. You've made sure." },
    ],
  },
  {
    key: "stars", noun: ["MICHELIN-starred room", "MICHELIN-starred rooms"], pick: (t) => t.entry.list.id.startsWith("michelin"),
    levels: [
      { at: 3, title: "Star collector", quip: "The tyre people would be proud." },
      { at: 10, title: "Starstruck, professionally", quip: "You've stopped reading the prices. Brave." },
    ],
  },
  {
    key: "globe", noun: ["city", "cities"], count: "cities", pick: (t) => !ours(t),
    levels: [
      { at: 3, title: "Jet-lagged gourmand", quip: "Your passport is mostly crumbs." },
      { at: 6, title: "Frequent flyer, frequent diner", quip: "Airlines should give you points for this." },
    ],
  },
];

export type Cred = {
  key: string;
  /** 1 = first rung. Higher rungs read stronger. */
  level: number;
  title: string;
  /** What's true: "10 bars off the best-of lists, 6 from Asia's 50 Best Bars 2026." */
  fact: string;
  /** The joke. */
  quip: string;
  count: number;
  /** The lists behind it, most ticked first, so the app can open one. */
  lists: { id: string; title: string; been: number }[];
};

const capital = (s: string) => s.replace(/^the /, "The ");

function credFor(f: Family, ticks: Tick[], lang: Lang): Cred | null {
  const mine = ticks.filter(f.pick);
  if (!mine.length) return null;
  const places = new Map<string, Tick>();
  for (const t of mine) places.set(`${t.entry.keys[0]}|${cityKey(t.entry.city)}`, t);
  const cities = new Set(mine.map((t) => cityKey(t.entry.city)));
  const count = f.count === "cities" ? cities.size : places.size;
  const rung = [...f.levels].reverse().find((l) => count >= l.at);
  if (!rung) return null;
  const perList = new Map<string, { id: string; title: string; been: Set<string> }>();
  for (const t of mine) {
    const l = t.entry.list;
    const row = perList.get(l.id) ?? { id: l.id, title: capital(l.label), been: new Set<string>() };
    row.been.add(`${t.entry.keys[0]}|${cityKey(t.entry.city)}`);
    perList.set(l.id, row);
  }
  const lists = [...perList.values()].map((l) => ({ id: l.id, title: l.title, been: l.been.size })).sort((a, b) => b.been - a.been);
  const [singular, plural] = f.noun;
  let fact: string;
  if (f.count === "cities") fact = `Best-of lists ticked in ${count} cities.`;
  else if (count === 1) {
    const only = [...places.values()][0];
    fact = `One ${singular} off the best-of lists: ${only.entry.name}, ${only.entry.city}.`;
  } else if (lists.length === 1) fact = `${count} ${plural} off the best-of lists, all from ${lists[0].title}.`;
  else fact = `${count} ${plural} off the best-of lists, ${lists[0].been} from ${lists[0].title}.`;
  const step = f.levels.indexOf(rung), only = f.count !== "cities" && count === 1 ? [...places.values()][0].entry : undefined;
  const words = credWords(lang, f.key, step, { count, cities: f.count === "cities", only, list: lists[0], lists: lists.length });
  return { key: f.key, level: step + 1, title: rung.title, fact, quip: rung.quip, ...words, count, lists };
}

/** Everything they've earned, strongest first, in the reader's language. */
export function credsFrom(visits: TickVisit[], lang: Lang = "en"): Cred[] {
  const ticks = [...guideTicks(visits).values()];
  return FAMILIES.map((f) => credFor(f, ticks, lang))
    .filter((c): c is Cred => c !== null)
    .sort((a, b) => b.level - a.level || b.count - a.count);
}
