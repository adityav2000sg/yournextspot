import { PlaceIndex, type MatchPlace } from "./placeMatch.js";

/**
 * Taste twin: the friend whose verdicts line up with yours on the places you've both been.
 * Pure (no database) so tests can load it on its own.
 *
 * Verdicts are 1-5 (Never again, Meh, Solid, Would go back, Obsessed). A shared place is the same venue however
 * each of you saved it (same Apple ID, or the same name within 200 m). Each person's latest verdict counts: it's
 * what they think now.
 */

export type TwinVisit = {
  applePlaceId: string | null;
  customName: string | null;
  customCategory: string | null;
  city: string | null;
  lat: number | null;
  lng: number | null;
  verdict: number | null;
  visitDate: Date;
};

export type TasteMatch = {
  shared: number;
  /** 0-100: how close your verdicts are, on average (same verdict = 100, Never again vs Obsessed = 0). */
  agreement: number;
  bothLoved: { name: string; city: string | null }[];
  splits: { name: string; city: string | null; mine: number; theirs: number }[];
};

/** Fewer shared places than this and a percentage would mean nothing. */
export const MIN_SHARED = 3;

export function asPlace(v: TwinVisit): MatchPlace {
  const name = (v.customName ?? "").trim();
  return {
    key: v.applePlaceId || `name:${name.toLowerCase()}|${(v.city ?? "").trim().toLowerCase()}`,
    name,
    experience: v.customCategory ?? "restaurant",
    city: v.city,
    lat: v.lat,
    lng: v.lng,
    applePlaceId: v.applePlaceId,
  };
}

type Seen = { who: "me" | "them"; verdict: number; date: Date; name: string; city: string | null };

function latest(items: Seen[], who: "me" | "them") {
  let best: Seen | undefined;
  for (const i of items) if (i.who === who && (!best || i.date > best.date)) best = i;
  return best;
}

export function compareTaste(mine: TwinVisit[], theirs: TwinVisit[]): TasteMatch {
  const index = new PlaceIndex<Seen>();
  for (const [who, vs] of [["me", mine], ["them", theirs]] as const) {
    for (const v of vs) {
      if (v.verdict == null || v.verdict < 1 || v.verdict > 5 || !(v.customName ?? "").trim()) continue;
      index.add(asPlace(v), { who, verdict: v.verdict, date: v.visitDate, name: v.customName!.trim(), city: v.city });
    }
  }
  const rows: { name: string; city: string | null; mine: number; theirs: number }[] = [];
  for (const g of index.groups) {
    const a = latest(g.items, "me");
    const b = latest(g.items, "them");
    if (a && b) rows.push({ name: a.name, city: a.city, mine: a.verdict, theirs: b.verdict });
  }
  const agreement = rows.length ? Math.round((rows.reduce((s, r) => s + (1 - Math.abs(r.mine - r.theirs) / 4), 0) / rows.length) * 100) : 0;
  const bothLoved = rows.filter((r) => r.mine === 5 && r.theirs === 5);
  const fallbackLoved = bothLoved.length ? bothLoved : rows.filter((r) => r.mine >= 4 && r.theirs >= 4);
  const splits = rows
    .filter((r) => Math.abs(r.mine - r.theirs) >= 2)
    .sort((x, y) => Math.abs(y.mine - y.theirs) - Math.abs(x.mine - x.theirs) || x.name.localeCompare(y.name))
    .slice(0, 3);
  return {
    shared: rows.length,
    agreement,
    bothLoved: fallbackLoved.slice(0, 3).map(({ name, city }) => ({ name, city })),
    splits,
  };
}

/**
 * Who's your twin: the best agreement among friends with enough places in common. Agreement is shrunk towards
 * 50% when you share only a few places, so 3 lucky matches don't beat 20 close ones.
 */
export function pickTwin<F>(matches: { friend: F; match: TasteMatch }[]) {
  const eligible = matches.filter((m) => m.match.shared >= MIN_SHARED);
  const score = (m: TasteMatch) => (m.agreement * m.shared + 50 * 3) / (m.shared + 3);
  eligible.sort((a, b) => score(b.match) - score(a.match) || b.match.shared - a.match.shared);
  return eligible[0] ?? null;
}

export type SharedPlace<V> = { mine: V; theirs: V; myCount: number; theirCount: number; at: Date };

/**
 * Every place you and one friend have both logged, the same venue however each of you saved it. Each side carries
 * its latest visit (what you each think now) and how many times you've each been. Places you both loved come first,
 * then the most recent.
 */
export function sharedPlaces<V extends TwinVisit>(mine: V[], theirs: V[]): SharedPlace<V>[] {
  const index = new PlaceIndex<{ who: "me" | "them"; v: V }>();
  for (const [who, vs] of [["me", mine], ["them", theirs]] as const) {
    for (const v of vs) {
      if (v.verdict == null || v.verdict < 1 || v.verdict > 5 || !(v.customName ?? "").trim()) continue;
      index.add(asPlace(v), { who, v });
    }
  }
  const out: SharedPlace<V>[] = [];
  for (const g of index.groups) {
    const a = g.items.filter((i) => i.who === "me").map((i) => i.v);
    const b = g.items.filter((i) => i.who === "them").map((i) => i.v);
    if (!a.length || !b.length) continue;
    const newest = (xs: V[]) => xs.reduce((x, y) => (y.visitDate > x.visitDate ? y : x));
    const m = newest(a), t = newest(b);
    out.push({ mine: m, theirs: t, myCount: a.length, theirCount: b.length, at: m.visitDate > t.visitDate ? m.visitDate : t.visitDate });
  }
  const loved = (s: SharedPlace<V>) => ((s.mine.verdict ?? 0) >= 4 ? 1 : 0) + ((s.theirs.verdict ?? 0) >= 4 ? 1 : 0);
  return out.sort((x, y) => loved(y) - loved(x) || y.at.getTime() - x.at.getTime());
}
