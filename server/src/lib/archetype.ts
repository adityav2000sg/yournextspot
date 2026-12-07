/**
 * Your eating "type", worked out from what you log: when you go, what kind of places, how often you go back,
 * how far you roam and what the places are like. Shown on the Chili card and in the app.
 * Pure: give it visits (with any tags we have for the places), get the type, a line and a few facts.
 */

export type Kind = "restaurant" | "coffee" | "bar";

export type ArchVisit = {
  kind: Kind;
  moment: string;        // "Breakfast", "Late night", "Early morning"…
  verdict: number;       // 1 never again … 5 obsessed (0 unknown)
  city: string;
  area: string;
  place: string;         // a stable key for the venue (brand-level is fine)
  name: string;
  date: Date;
  order?: string;
  aesthetic?: number;    // 0–3 from our place tags
  priceTier?: number;    // 1–4
  setting?: string;      // hawker | mall | standalone…
  hiddenGem?: boolean;
};

export type Archetype = {
  key: string;
  title: string;
  line: string;
  /** Colour accent for the card's glow, as RGB. */
  accent: [number, number, number];
  mix: Record<Kind, number>;        // shares, 0–1
  peak: string;                     // "Friday dinners"
  goTo: string;                     // most-visited loved place
  usual: string;                    // most-ordered thing
  facts: string[];                  // short lines for the back of the card
};

type Type = { key: string; title: string; line: string; accent: [number, number, number] };

export const TYPES: Record<string, Type> = {
  newcomer: { key: "newcomer", title: "The Newcomer", line: "A few spots in. The good part starts now.", accent: [255, 196, 150] },
  night: { key: "night", title: "The Night Owl", line: "Your best meals start when the kitchen's nearly closed.", accent: [255, 120, 70] },
  brunch: { key: "brunch", title: "The Brunch Romantic", line: "Eggs, good light and nowhere to be.", accent: [255, 190, 140] },
  ritual: { key: "ritual", title: "The Morning Ritualist", line: "Same cup, right time, every single day.", accent: [226, 160, 90] },
  cafe: { key: "cafe", title: "The Café Hopper", line: "Never the same flat white twice.", accent: [214, 140, 62] },
  cocktail: { key: "cocktail", title: "The Cocktail Scout", line: "You know the bartender's name and the off-menu drink.", accent: [200, 40, 78] },
  aesthete: { key: "aesthete", title: "The Aesthete", line: "If the room isn't beautiful, you're not staying.", accent: [255, 224, 196] },
  connoisseur: { key: "connoisseur", title: "The Connoisseur", line: "Tasting menus, a proper wine list, no regrets.", accent: [232, 190, 120] },
  street: { key: "street", title: "The Street Food Purist", line: "Plastic stools, perfect food.", accent: [240, 110, 50] },
  gem: { key: "gem", title: "The Gem Hunter", line: "You found it before it had a queue.", accent: [250, 150, 110] },
  explorer: { key: "explorer", title: "The Explorer", line: "A new neighbourhood every time you're hungry.", accent: [255, 140, 90] },
  globetrotter: { key: "globetrotter", title: "The Globetrotter", line: "More cities on your map than most people's holidays.", accent: [255, 170, 110] },
  loyalist: { key: "loyalist", title: "The Loyalist", line: "When you find the one, you go back. Again.", accent: [229, 67, 45] },
  critic: { key: "critic", title: "The Tough Critic", line: "Top marks are earned, not given.", accent: [210, 80, 60] },
  enthusiast: { key: "enthusiast", title: "The Enthusiast", line: "Every meal's a good one when you're this keen.", accent: [255, 110, 80] },
};

const MORNING = new Set(["Breakfast", "Brunch", "Early morning", "Morning"]);
const LATE = new Set(["Late night"]);
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const SHORT_DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

/** The IANA zone if it's one this server knows (e.g. "Asia/Singapore"), else null. */
export function validTimeZone(tz: unknown): string | null {
  if (typeof tz !== "string" || !tz || tz.length > 64) return null;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return tz;
  } catch {
    return null;
  }
}

const weekdayFormats = new Map<string, Intl.DateTimeFormat>();
/** Day of the week (0 = Sunday) where the person is, not where the server is. */
export function weekdayIn(date: Date, timeZone: string): number {
  if (timeZone === "UTC") return date.getUTCDay();
  let f = weekdayFormats.get(timeZone);
  if (!f) {
    f = new Intl.DateTimeFormat("en-US", { timeZone, weekday: "short" });
    weekdayFormats.set(timeZone, f);
  }
  const i = SHORT_DAYS.indexOf(f.format(date));
  return i >= 0 ? i : date.getUTCDay();
}

function top<T>(xs: T[]): [T, number] | null {
  const m = new Map<T, number>();
  for (const x of xs) m.set(x, (m.get(x) ?? 0) + 1);
  let best: [T, number] | null = null;
  for (const [k, n] of m) if (!best || n > best[1]) best = [k, n];
  return best;
}

const plural = (moment: string) => {
  const m = moment.toLowerCase();
  if (m === "lunch") return "lunches";
  if (m === "brunch") return "brunches";
  if (m === "late night") return "late nights";
  if (m === "early morning") return "early mornings";
  return m.endsWith("s") ? m : m + "s";
};

/** `timeZone` (IANA, default UTC) decides which day of the week each visit fell on. */
export function archetype(visits: ArchVisit[], opts: { timeZone?: string } = {}): Archetype {
  const timeZone = validTimeZone(opts.timeZone) ?? "UTC";
  const n = visits.length;
  const mix: Record<Kind, number> = { restaurant: 0, coffee: 0, bar: 0 };
  for (const v of visits) mix[v.kind] += 1;
  if (n) for (const k of Object.keys(mix) as Kind[]) mix[k] = mix[k] / n;

  const places = new Set(visits.map((v) => v.place));
  const cities = new Set(visits.map((v) => v.city).filter(Boolean));
  const areas = new Set(visits.map((v) => `${v.city}|${v.area}`).filter((a) => !a.endsWith("|")));
  const share = (f: (v: ArchVisit) => boolean) => (n ? visits.filter(f).length / n : 0);
  const tagged = visits.filter((v) => v.aesthetic !== undefined);
  const priced = visits.filter((v) => v.priceTier !== undefined);
  const avg = (xs: number[]) => (xs.length ? xs.reduce((a, x) => a + x, 0) / xs.length : 0);
  const rated = visits.filter((v) => v.verdict > 0);

  // How strongly each type fits; the strongest one at 1 or more wins.
  const fit: [string, number][] = [];
  if (n >= 4) {
    const late = share((v) => LATE.has(v.moment) || (v.kind === "bar" && v.moment === "Evening"));
    fit.push(["night", late / 0.4]);
    const mornings = visits.filter((v) => MORNING.has(v.moment));
    const morning = mornings.length / n;
    const coffeeMornings = mornings.filter((v) => v.kind === "coffee").length;
    fit.push([coffeeMornings > mornings.length / 2 ? "ritual" : "brunch", morning / 0.4]);
    if (new Set(visits.filter((v) => v.kind === "coffee").map((v) => v.place)).size >= 3) fit.push(["cafe", mix.coffee / 0.5]);
    fit.push(["cocktail", mix.bar / 0.4]);
    if (tagged.length >= 4) fit.push(["aesthete", avg(tagged.map((v) => v.aesthetic!)) / 1.8]);
    if (priced.length >= 4) fit.push(["connoisseur", (avg(priced.map((v) => v.priceTier!)) - 1) / 2]);
    fit.push(["street", share((v) => v.setting === "hawker") / 0.3]);
    fit.push(["gem", share((v) => !!v.hiddenGem) / 0.3]);
    if (places.size >= 8 && places.size / n >= 0.85) fit.push(["explorer", areas.size / 8]);
    fit.push(["globetrotter", cities.size / 4]);
    if (places.size >= 2) fit.push(["loyalist", n / places.size / 1.7]);
    if (rated.length >= 8) {
      fit.push(["critic", (3.6 - avg(rated.map((v) => v.verdict))) / 0.6]);
      fit.push(["enthusiast", rated.filter((v) => v.verdict === 5).length / rated.length / 0.5]);
    }
  }
  fit.sort((a, b) => b[1] - a[1]);
  const pick = fit[0] && fit[0][1] >= 1 ? fit[0][0]
    : n < 4 ? "newcomer"
    : mix.coffee >= mix.bar && mix.coffee >= mix.restaurant ? "cafe"
    : mix.bar > mix.restaurant ? "cocktail"
    : places.size / Math.max(1, n) >= 0.8 ? "explorer" : "loyalist";
  const t = TYPES[pick];

  // The facts: when you usually go, your go-to, your usual order. Visits with no moment can't say when ("Friday s").
  const peakPair = top(visits.filter((v) => v.moment.trim()).map((v) => `${weekdayIn(v.date, timeZone)}|${v.moment.trim()}`));
  let peak = "";
  if (peakPair && peakPair[1] >= 2) {
    const [d, m] = peakPair[0].split("|");
    peak = `${DAYS[Number(d)]} ${plural(m)}`;
  }
  const loved = visits.filter((v) => v.verdict >= 4);
  const goToPair = top((loved.length ? loved : visits).map((v) => v.name));
  const goTo = goToPair ? goToPair[0] : "";
  const orders = visits.flatMap((v) => (v.order ?? "").split(/[,;\n]/).map((s) => s.trim()).filter((s) => s.length > 1));
  const usualPair = top(orders.map((o) => o.toLowerCase()));
  const usual = usualPair && usualPair[1] >= 2 ? orders.find((o) => o.toLowerCase() === usualPair[0])! : "";

  const pct = (x: number) => `${Math.round(x * 100)}%`;
  const facts = [
    n ? `Restaurants ${pct(mix.restaurant)} · Coffee ${pct(mix.coffee)} · Bars ${pct(mix.bar)}` : "",
    places.size ? `${places.size} ${places.size === 1 ? "spot" : "spots"} in ${Math.max(1, cities.size)} ${cities.size === 1 ? "city" : "cities"}, ${areas.size} ${areas.size === 1 ? "area" : "areas"}` : "",
    peak ? `Usually out: ${peak}` : "",
    usual ? `Your usual: ${usual}` : "",
  ].filter(Boolean);

  return { key: t.key, title: t.title, line: t.line, accent: t.accent, mix, peak, goTo, usual, facts };
}
