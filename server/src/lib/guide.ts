import { GUIDE_LISTS, type GuideKind, type GuideList } from "../data/guides.js";
import { brandKey, normName } from "./placeMatch.js";

/**
 * Who vouches for a place: the published guides in data/guides.ts. A pick from Recommend me needs a vote behind it
 * (a guide, the food press, a friend, people with your taste, or your own favourite); this is the guide part.
 */

/** Words that say what a place is rather than which place it is. */
const GENERIC = new Set(["the", "cafe", "coffee", "bar", "restaurant", "kitchen", "and", "by", "at", "co", "sg", "roasters", "roastery",
  "specialty", "espresso", "house", "singapore"]);

/** City names as Apple gives them, folded to the name each list uses. */
const CITY_ALIASES: Record<string, string> = {
  "new york city": "new york", nyc: "new york", manhattan: "new york", brooklyn: "new york",
  "makati city": "makati", "ho chi minh": "ho chi minh city", saigon: "ho chi minh city", bangalore: "bengaluru",
  "ciudad de mexico": "mexico city", cdmx: "mexico city", "central": "hong kong", "central and western": "hong kong",
  "wan chai": "hong kong", "sheung wan": "hong kong", "tsim sha tsui": "hong kong", "causeway bay": "hong kong", kowloon: "hong kong",
  admiralty: "hong kong", shibuya: "tokyo", minato: "tokyo", chuo: "tokyo", chiyoda: "tokyo", shinjuku: "tokyo", meguro: "tokyo",
  setagaya: "tokyo", taito: "tokyo", shinagawa: "tokyo", westminster: "london", "city of london": "london", "bengaluru urban": "bengaluru",
  "krung thep maha nakhon": "bangkok", "kuala lumpur federal territory": "kuala lumpur", "monte carlo": "monaco",
  // North America, as Apple names cities and boroughs.
  queens: "new york", "the bronx": "new york", bronx: "new york", "long island city": "new york",
  washington: "washington dc", "washington d c": "washington dc", "district of columbia": "washington dc",
  "pocantico hills": "tarrytown", "sleepy hollow": "tarrytown",
  cuauhtemoc: "mexico city", "miguel hidalgo": "mexico city", "ciudad de mexico cdmx": "mexico city",
  quebec: "quebec city", "ville de quebec": "quebec city", "montreal quebec": "montreal",
  "san francisco county": "san francisco", "new orleans parish": "new orleans",
  // Middle East and Latin America.
  "dubai marina": "dubai", "downtown dubai": "dubai", "jumeirah": "dubai", "difc": "dubai", "palm jumeirah": "dubai",
  "al zamalek": "cairo", zamalek: "cairo", "giza governorate": "giza", "al haram": "giza",
  "ciudad de panama": "panama city", panama: "panama city", "guatemala": "guatemala city",
  "ciudad de guatemala": "guatemala city", "bogota d c": "bogota", "santiago de chile": "santiago", "caba": "buenos aires",
  "ciudad autonoma de buenos aires": "buenos aires", "miraflores": "lima", "barranco": "lima",
  // Districts and local-script names Apple gives as the town, seen in the 29 December check.
  "marrakesh": "marrakech", "مراكش": "marrakech", "القاهرة": "cairo", "new cairo": "cairo", "الدار البيضاء": "casablanca", "dar el beida": "casablanca",
  "al kuwayt": "kuwait city", "kuwait": "kuwait city", "ad diriyah": "riyadh", "sandton": "johannesburg", "randburg": "johannesburg", "eti osa": "lagos",
  "ikeja": "lagos", "lekki": "lagos", "victoria island": "lagos", "ikoyi": "lagos", "providencia": "santiago", "vitacura": "santiago",
  "las condes": "santiago", "nunoa": "santiago", "la reina": "santiago", "hoan kiem": "hanoi", "cua nam": "hanoi", "ba dinh": "hanoi",
  "dong da": "hanoi", "tay ho": "hanoi", "district 1": "ho chi minh city", "ben thanh": "ho chi minh city", "phu nhuan": "ho chi minh city", "sai gon": "ho chi minh city",
  "an khanh": "ho chi minh city", "thao dien": "ho chi minh city", "wanhua district": "taipei", "daan district": "taipei", "xinyi district": "taipei",
  "zhongzheng district": "taipei",
  // Europe, as Apple names cities in English and in the local language.
  warszawa: "warsaw", lisboa: "lisbon", "brighton and hove": "brighton", "saint helier": "st helier", leith: "edinburgh",
  "dublin city": "dublin", "city of edinburgh": "edinburgh", "glasgow city": "glasgow", "porto municipality": "porto",
  "saint helena": "st helena", "st helena": "st helena", "carmel": "carmel-by-the-sea", "carmel by the sea": "carmel-by-the-sea",
  donostia: "san sebastian", "donostia san sebastian": "san sebastian", "donostia san sebastian gipuzkoa": "san sebastian",
  alacant: "alicante", eivissa: "ibiza", "ibiza town": "ibiza", javea: "xabia", sevilla: "seville", "palma de mallorca": "palma",
  calpe: "calp", "valencia city": "valencia", axpe: "atxondo",
  milano: "milan", roma: "rome", firenze: "florence", napoli: "naples", venezia: "venice", torino: "turin", genova: "genoa",
  munchen: "munich", koln: "cologne", nurnberg: "nuremberg", hannover: "hanover", "frankfurt am main": "frankfurt",
  wien: "vienna", praha: "prague", "praha 1": "prague", athina: "athens", thira: "santorini", oia: "santorini", fira: "santorini",
  "den haag": "the hague", "s gravenhage": "the hague",
  beyoglu: "istanbul", fatih: "istanbul", kadikoy: "istanbul", sisli: "istanbul", besiktas: "istanbul", uskudar: "istanbul", sariyer: "istanbul",
  // Asia, where Apple often names the district.
  "kyoto city": "kyoto", "osaka city": "osaka", "taipei city": "taipei", "da nang city": "da nang", "ha noi": "hanoi",
  delhi: "new delhi", "south delhi": "new delhi", "central delhi": "new delhi", bombay: "mumbai", "greater mumbai": "mumbai",
  "jongno gu": "seoul", "gangnam gu": "seoul", "mapo gu": "seoul", "yongsan gu": "seoul", "seongdong gu": "seoul", "seodaemun gu": "seoul",
  "north kuta": "canggu", "kuta utara": "canggu", kerobokan: "seminyak", "city of cape town": "cape town", "abu dhabi city": "abu dhabi",
  "phuket town": "phuket", "mueang phuket": "phuket", "mueang chiang mai": "chiang mai", "george town": "penang", "georgetown penang": "penang",
};
export function cityKey(city: string): string {
  const n = normName(city);
  return CITY_ALIASES[n] ?? n;
}

const sig = (n: string) => n.split(" ").filter((w) => w && !GENERIC.has(w)).join(" ");

type Entry = { name: string; aliases: string[]; keys: string[]; sigs: string[]; kind: GuideKind; city: string; rank?: number; /** Its place in the list, from 0. */ at: number; list: GuideList };

function parse(): Map<string, Entry[]> {
  const byCity = new Map<string, Entry[]>();
  for (const list of GUIDE_LISTS) {
    for (const [at, row] of list.rows.trim().split("\n").entries()) {
      const [rank, names, city] = row.split("|").map((s) => s.trim());
      if (!names || !city) continue;
      const aliases = names.split("/").map((s) => s.trim()).filter(Boolean);
      const keys = aliases.map(normName);
      const e: Entry = {
        name: aliases[0], aliases, keys, sigs: keys.map(sig).filter(Boolean), kind: list.kind, city,
        rank: rank ? Number(rank) : undefined, at, list,
      };
      const k = cityKey(city);
      byCity.set(k, [...(byCity.get(k) ?? []), e]);
    }
  }
  return byCity;
}
const INDEX = parse();

/** Apple sometimes files a bar or café as a restaurant; a café is never a bar, though. */
function kindOk(entry: GuideKind, cand: string): boolean {
  if (!cand || entry === cand) return true;
  return entry !== "coffee" && cand !== "coffee";
}

function matches(e: Entry, name: string, kind: string): boolean {
  const n = normName(name), s = sig(n), b = brandKey(name);
  if (!n) return false;
  for (let i = 0; i < e.keys.length; i++) {
    const key = e.keys[i], ks = sig(key);
    // Same name: any kind when it's two real words or more, a fitting kind when it's one.
    if (key === n || key === b) {
      if ((ks || key).split(" ").length >= 2 || kindOk(e.kind, kind)) return true;
    }
    // The same once "Coffee", "Bar", "The"... are set aside ("Meta Restaurant" is Meta). A one-word name like that
    // needs exactly the same kind, so the bar Native is never "Native Kitchen".
    if (ks && ks === s && (ks.split(" ").length >= 2 || !kind || kind === e.kind)) return true;
    // One name starts the other ("Chye Seng Huat Hardware Coffee Bar"), with at least two real words in common.
    const [short, long] = key.length <= n.length ? [key, n] : [n, key];
    if (sig(short).split(" ").filter(Boolean).length >= 2 && long.startsWith(short + " ") && kindOk(e.kind, kind)) return true;
  }
  return false;
}

/** `everyday`: where people go on a normal day (a local favourite, a Bib Gourmand), rather than an award. */
export type GuideVote = { weight: number; line: string; source: string; url: string; lists: number; everyday: boolean;
  /** Only the city's own press names it, no award or guide. */ local: boolean;
  /** Between two places with the same weight, the lower one comes first. */ lead: number };

/** More stars, a higher rank, or an earlier spot in a magazine's list goes first. */
const leadOf = (e: Entry) => (e.list.id.startsWith("michelin-") ? [40, 20, 5, 1][e.rank ?? 1] ?? 20 : e.rank ?? (e.list.local ? e.at : 30));

/** The guides that name this place in this city, folded into one vote: the strongest list's line, plus how many more. */
export function matchGuide(name: string, kind: string, city: string): GuideVote | undefined {
  const entries = INDEX.get(cityKey(city));
  if (!entries) return undefined;
  const hits = entries.filter((e) => matches(e, name, kind));
  if (!hits.length) return undefined;
  const ids = new Set(hits.map((h) => h.list.group ?? h.list.id));
  hits.sort((a, b) => b.list.weight - a.list.weight || (a.rank ?? 999) - (b.rank ?? 999));
  const top = hits[0];
  const more = ids.size - 1;
  return {
    weight: top.list.weight + 0.5 * Math.min(2, more),
    line: top.list.line(top.rank) + (more > 0 ? `, and ${more} more list${more === 1 ? "" : "s"}` : ""),
    source: top.list.label, url: top.list.url, lists: ids.size, everyday: Boolean(top.list.local) || top.list.weight <= 2,
    local: hits.every((h) => h.list.local), lead: leadOf(top),
  };
}

export type GuidePlace = { name: string; kind: GuideKind; line: string; source: string; url: string; lists: number; weight: number; everyday: boolean; local: boolean; lead: number };

/** Takes turns between an award and an everyday place, awards first, for as long as there are both. */
export function takeTurns<T>(places: T[], everyday: (p: T) => boolean): T[] {
  const awards = places.filter((p) => !everyday(p)), local = places.filter(everyday), out: T[] = [];
  for (let i = 0; i < Math.max(awards.length, local.length); i++) {
    if (awards[i]) out.push(awards[i]);
    if (local[i]) out.push(local[i]);
  }
  return out;
}

/** Of all kinds at once: half restaurants, then cafés and bars, so the first screen is a city and not one kind of meal. */
const TURNS: GuideKind[] = ["restaurant", "coffee", "restaurant", "bar"];

/**
 * Every place the guides name in a city, one row per place, strongest first and mixed: someone landing there sees
 * where locals go next to what critics rate, in any slice from the top.
 */
export function guideFor(city: string, kind?: string): GuidePlace[] {
  const entries = (INDEX.get(cityKey(city)) ?? []).filter((e) => !kind || e.kind === kind);
  const seen = new Map<string, GuidePlace>(), spellings = new Set<string>();
  for (const e of entries) {
    const k = e.sigs[0] || e.keys[0], also = e.sigs.map((s) => `${e.kind}|${s}`);
    // Two lists can lead with different spellings of one place ("Starita", "Pizzeria Starita a Materdei").
    if (seen.has(k) || also.some((s) => spellings.has(s))) continue;
    const v = matchGuide(e.name, e.kind, city);
    if (!v) continue;
    seen.set(k, { name: e.name, kind: e.kind, ...v });
    for (const s of also) spellings.add(s);
  }
  const best = [...seen.values()].sort((a, b) => b.weight - a.weight || a.lead - b.lead);
  const of = (k: GuideKind) => takeTurns(best.filter((p) => p.kind === k), (p) => p.everyday);
  const left = { restaurant: of("restaurant"), coffee: of("coffee"), bar: of("bar") }, out: GuidePlace[] = [];
  while (out.length < best.length) for (const k of TURNS) { const p = left[k].shift(); if (p) out.push(p); }
  return out;
}

/** Cities any guide covers, for the app to know where the guide is worth asking for. */
export function guideCities(): string[] {
  return [...INDEX.keys()];
}

export type GuideEntry = Entry;

/** Every place on every list, one entry per list it's on. */
export const GUIDE_ENTRIES: Entry[] = [...INDEX.values()].flat();

/** The list entries this place counts for (one per list that names it), for guide progress. */
export function guideEntriesFor(name: string, kind: string, city: string): Entry[] {
  return (INDEX.get(cityKey(city)) ?? []).filter((e) => matches(e, name, kind));
}
