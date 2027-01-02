import { GUIDE_CITY_PLACES } from "../data/guideCityPlaces.js";
import { cityKey, guideFor, takeTurns, type GuidePlace } from "./guide.js";
import type { GuideKind } from "../data/guides.js";
import { brandKey, metres, type MatchPlace } from "./placeMatch.js";

/**
 * The city guide (Chili Pro): the places worth a trip's time in one city, best first, each with the vote behind it.
 * Pure, so tests can load it on its own. The phone finds each place on Apple Maps, then lays the days out by area.
 *
 * Votes, strongest first: friends, people on Chili (three or more), the big lists, and Google's crowd. Several votes
 * for one place add up, and the strongest one is the line shown.
 */
export type PlanVote = { kind: "friend" | "chili" | "guide" | "crowd"; line: string; source?: string; url?: string };
export type PlanKind = "restaurant" | "coffee" | "bar";
export type PlanSpot = {
  name: string;
  kind: PlanKind;
  /** Where it is, when a person logged it. Null for a list (a name only) and for the crowd: see `hint`. */
  place: MatchPlace | null;
  /** Google's own position, only to find the same place on Apple Maps. Never to be kept (Places terms). */
  hint?: { lat: number; lng: number };
  votes: PlanVote[];
  score: number;
  /** A dish the person loves that this place is a good bet for, so the phone can put it at dinner. */
  dish?: string;
};
export type PlanInput = { name: string; kind: string; place?: MatchPlace | null; hint?: { lat: number; lng: number }; vote: PlanVote; weight: number; dish?: string; /** Somewhere people go on a normal day, not an award. */ everyday?: boolean };

const kindFor = (k: string): PlanKind => (k === "coffee" || k === "cafe" ? "coffee" : k === "bar" ? "bar" : "restaurant");

/** How many of each kind go back: enough for a week, with some left to swap in. */
export const PLAN_LIMIT: Record<PlanKind, number> = { restaurant: 24, coffee: 14, bar: 12 };

/** Starred tables that lead when nobody they know vouches for them: about one a day. The rest wait behind everyday places. */
export const STAR_LIMIT = 7;
export const isStarred = (s: PlanSpot) => s.votes.some((v) => v.kind === "guide" && /\bMICHELIN stars?\b/.test(v.line)) && !s.votes.some((v) => v.kind === "friend" || v.kind === "chili");

export function buildPlan(inputs: PlanInput[], never: Iterable<string> = [], stars = STAR_LIMIT, mix = true): PlanSpot[] {
  const no = new Set([...never].map(brandKey).filter(Boolean));
  const spots = new Map<string, PlanSpot & { top: number; everyday: boolean }>();
  for (const i of inputs) {
    const key = brandKey(i.name);
    if (!key || no.has(key)) continue;
    const cur = spots.get(key);
    if (!cur) {
      spots.set(key, { name: i.name, kind: kindFor(i.kind), place: i.place ?? null, ...(i.hint ? { hint: i.hint } : {}), votes: [i.vote], score: i.weight, ...(i.dish ? { dish: i.dish } : {}), top: i.weight, everyday: Boolean(i.everyday) });
      continue;
    }
    // A second vote for the same place counts for half: agreement matters, but not as much as who said it.
    cur.score += i.weight / 2;
    if (i.weight > cur.top) { cur.votes.unshift(i.vote); cur.top = i.weight; cur.everyday = Boolean(i.everyday); } else cur.votes.push(i.vote);
    if (!cur.place && i.place) { cur.place = i.place; cur.name = i.name; cur.kind = kindFor(i.kind); }
    if (!cur.hint && i.hint) cur.hint = i.hint;
    if (!cur.dish && i.dish) cur.dish = i.dish;
  }
  const left = { ...PLAN_LIMIT };
  let tables = stars;
  const people = (s: PlanSpot) => s.votes.some((v) => v.kind === "friend" || v.kind === "chili") || Boolean(s.dish);
  // On a tie, people come before lists, by name; lists keep their own order, so the higher rank stays first.
  const best = [...spots.values()].sort((a, b) => b.score - a.score || Number(people(b)) - Number(people(a)) || (people(a) ? a.name.localeCompare(b.name) : 0));
  const spare = new Set(best.filter((s) => isStarred(s) && tables-- <= 0));
  // People first. Then awards and everyday places take turns, so a trip is where locals go as well as what critics rate.
  const main = best.filter((s) => !spare.has(s));
  const lists = main.filter((s) => !people(s) && s.votes.some((v) => v.kind === "guide")), crowd = main.filter((s) => !people(s) && !lists.includes(s));
  const mixed = mix ? [...main.filter(people), ...takeTurns(lists, (s) => s.everyday), ...crowd] : main;
  return [...mixed, ...spare]
    .filter((s) => left[s.kind]-- > 0)
    .map(({ top: _top, everyday: _everyday, ...s }) => ({ ...s, score: Math.round(s.score * 100) / 100 }));
}

export type TripCity = { name: string; country: string; lat: number; lng: number; votes: number };
/** A friend's favourite counts for three places on a list. */
const FRIEND_VOTE = 3;

/** Local favourites count a little: how many there are says how many magazines were read, not how good the city is. */
const LOCAL_VOTES = 5;
const votesFor = (city: string) => {
  const places = guideFor(city), local = places.filter((p) => p.local).length;
  return places.length - local + Math.min(LOCAL_VOTES, local);
};

/** The cities worth a trip in one country, best first: the guides' cities, and wherever friends loved somewhere. */
export function tripCities(country: string, friendPlaces: { city: string | null; lat: number | null; lng: number | null }[]): TripCity[] {
  const cc = country.toUpperCase(), out = new Map<string, TripCity>();
  for (const row of GUIDE_CITY_PLACES.trim().split("\n")) {
    const [name, c, lat, lng] = row.split("|");
    if (c === cc) out.set(cityKey(name), { name, country: cc, lat: Number(lat), lng: Number(lng), votes: votesFor(name) });
  }
  for (const p of friendPlaces) {
    if (!p.city || p.lat == null || p.lng == null) continue;
    const k = cityKey(p.city), cur = out.get(k);
    if (cur) cur.votes += FRIEND_VOTE;
    else out.set(k, { name: p.city, country: cc, lat: p.lat, lng: p.lng, votes: FRIEND_VOTE });
  }
  return [...out.values()].sort((a, b) => b.votes - a.votes || a.name.localeCompare(b.name)).slice(0, 12);
}

/** The guides' cities around a spot, nearest first, for when the city they asked about has no votes. */
export function citiesNear(at: { lat: number; lng: number }, within: number, not = ""): { name: string; country: string; lat: number; lng: number; metres: number }[] {
  return GUIDE_CITY_PLACES.trim().split("\n").map((row) => {
    const [name, country, lat, lng] = row.split("|");
    return { name, country, lat: Number(lat), lng: Number(lng), metres: metres(at, { lat: Number(lat), lng: Number(lng) }) };
  }).filter((c) => c.metres <= within && cityKey(c.name) !== cityKey(not)).sort((a, b) => a.metres - b.metres);
}

/** How far the next city's middle may be: Gurugram to New Delhi is 27 km, Sharjah to Dubai 32. */
const NEXT_DOOR_M = 50_000;

/** For each kind, the best few of the nearest city in the same country whose lists have any. Never across a border. */
export function neighbourPlaces(at: { lat: number; lng: number }, country: string, city: string, kinds: readonly GuideKind[], each = 6): (GuidePlace & { city: string })[] {
  const around = citiesNear(at, NEXT_DOOR_M, city).filter((c) => c.country === country.toUpperCase());
  const named = new Set<string>();
  return kinds.flatMap((kind) => {
    for (const c of around) {
      // One on a restaurant list and a bar list is offered once.
      const places = guideFor(c.name, kind).filter((p) => !named.has(p.name)).slice(0, each);
      for (const p of places) named.add(p.name);
      if (places.length) return places.map((p) => ({ ...p, city: c.name }));
    }
    return [];
  });
}
