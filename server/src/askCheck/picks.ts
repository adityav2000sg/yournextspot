import type { AskFilters } from "../lib/askChili.js";
import { isQuick, type Choosable, type Chosen } from "../lib/askPick.js";

/** The conversation somebody really had on 31 December, put to the model over a list like the one Chili's code makes. */
const p = (name: string, what: string, price: string | undefined, known: string): Choosable => ({ name, kind: "restaurant", what, price, known });
export const PICK_LIST: Choosable[] = [
  p("Berenjak", "Persian", undefined, "loved by people on Chili"),
  p("Shawerma Alfarooj", "Lebanese", undefined, "loved by people on Chili"),
  p("Za Za Slice", "Pizza", undefined, "loved by people on Chili"),
  p("Orfali Bros", "Contemporary", undefined, "MICHELIN: One star"),
  p("Row on 45", "Contemporary", "very expensive", "MICHELIN: Two stars"),
  p("Trèsind Studio", "Indian", "very expensive", "MICHELIN: Three stars"),
  p("3Fils", "Asian", undefined, "MICHELIN: Bib Gourmand"),
  p("Bait Maryam", "Levantine", "mid-priced", "MICHELIN: Bib Gourmand"),
  p("Goldfish", "Japanese", undefined, "MICHELIN: Bib Gourmand"),
  p("Zuma", "japanese restaurant", "very expensive", "4.6 from 5,800 people"),
  p("Pierchic", "seafood restaurant", "very expensive", "4.5 from 3,100 people"),
  p("Al Ustad Special Kabab", "persian restaurant", "cheap", "4.5 from 11,000 people"),
  p("Ravi Restaurant", "pakistani restaurant", "cheap", "4.3 from 16,000 people"),
  p("Nightjar Coffee", "coffee shop", "mid-priced", "4.6 from 2,000 people"),
];
export type PickCase = { said: string[]; filters: Partial<AskFilters>; not?: string[]; never: string[] };
const quick = ["Shawerma Alfarooj", "Za Za Slice", "Nightjar Coffee"], dear = ["Row on 45", "Trèsind Studio", "Zuma", "Pierchic"];
const eve = { occasion: "New Year's Eve dinner", from: "2026-12-31", to: "2026-12-31" };
export const PICK_CASES: PickCase[] = [
  { said: ["I need a place to go for New Years dinner"], filters: eve, never: [...quick, "Ravi Restaurant"] },
  { said: ["I need a place to go for New Years dinner", "with my wife"], filters: { ...eve, party: 2 }, never: [...quick, "Ravi Restaurant"] },
  { said: ["I need a place to go for New Years dinner", "with my wife", "Cheaper"], filters: { ...eve, party: 2, price: "cheap" }, never: [...quick, ...dear] },
  { said: ["I need a place to go for New Years dinner", "Somewhere new"], filters: { ...eve, isNew: true }, never: quick },
  { said: ["quick cheap lunch"], filters: { price: "cheap" }, never: [...dear, "Orfali Bros"] },
  { said: ["cena de Nochevieja con mi mujer"], filters: { ...eve, party: 2 }, never: quick },
];
/** As the live route does: for an occasion, counters are out before the model sees the list. */
export const listFor = (c: PickCase) => (c.filters.occasion ? PICK_LIST.filter((x) => !isQuick(x.name)) : PICK_LIST);
export function gradePick(c: PickCase, got: Chosen | null): string[] {
  if (!got) return ["no answer"];
  const names = got.picks.map((i) => listFor(c)[i].name), bad = names.filter((n) => c.never.includes(n)).map((n) => `picked ${n}`);
  if (!got.say) bad.push("said nothing");
  return bad;
}
