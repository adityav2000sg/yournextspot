import { PlaceIndex, type MatchPlace } from "./placeMatch.js";
import { cityKey } from "./guide.js";

/**
 * "Where should we go?": a few places that suit everyone picked. Pure (no database) so tests can load it on its own.
 *
 * A place makes it when someone wants to try it (it's on one of their lists and they haven't been) or someone loved
 * it (their latest verdict is Would go back or Obsessed), and nobody's latest verdict is Never again or Meh.
 * Wanting counts most, then loving it; somewhere none of you have been gets a nudge, somewhere you've all been
 * without all loving it drops back.
 */

export type TogetherPerson = {
  id: string;
  name: string;
  visits: { place: MatchPlace; verdict: number; visitDate: Date }[];
  saves: MatchPlace[];
};

export type TogetherPick = {
  place: MatchPlace;
  why: string;
  wants: string[];
  loved: { id: string; verdict: number }[];
  been: number;
  score: number;
};

export type TogetherOptions = {
  kind?: string;
  here?: { lat: number; lng: number };
  city?: string;
  radiusKm?: number;
  max?: number;
};

type Mark = { who: string; verdict?: number; at?: Date; saved?: boolean };

function km(a: { lat: number; lng: number }, b: { lat: number; lng: number }) {
  const r = Math.PI / 180;
  const h = Math.sin(((b.lat - a.lat) * r) / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(((b.lng - a.lng) * r) / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.sqrt(h));
}

const first = (name: string) => name.trim().split(/\s+/)[0] || "Friend";

/** "you", "Priya", "you and Priya", "Priya, Arjun and you", "all of you". */
function names(ids: string[], people: TogetherPerson[], viewerId: string): string {
  if (people.length > 2 && ids.length === people.length) return "all of you";
  if (people.length === 2 && ids.length === 2) return "you both";
  const others = ids.filter((id) => id !== viewerId).map((id) => first(people.find((p) => p.id === id)?.name ?? ""));
  const all = ids.includes(viewerId) ? [...others, "you"] : others;
  return all.length <= 1 ? all.join("") : `${all.slice(0, -1).join(", ")} and ${all.at(-1)}`;
}

const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

function wantLine(ids: string[], people: TogetherPerson[], viewerId: string) {
  const who = names(ids, people, viewerId);
  const one = ids.length === 1 && ids[0] !== viewerId;
  return `${cap(who)} ${one ? "wants" : "want"} to try it`;
}

function loveLine(loved: { id: string; verdict: number }[], people: TogetherPerson[], viewerId: string) {
  if (loved.length === 1) {
    const [l] = loved;
    if (l.id === viewerId) return l.verdict === 5 ? "You're obsessed with it" : "You'd go back";
    const n = first(people.find((p) => p.id === l.id)?.name ?? "");
    return l.verdict === 5 ? `${n}'s obsessed with it` : `${n} would go back`;
  }
  return `${cap(names(loved.map((l) => l.id), people, viewerId))} loved it`;
}

export function pickTogether(people: TogetherPerson[], viewerId: string, opts: TogetherOptions = {}): TogetherPick[] {
  const index = new PlaceIndex<Mark>();
  for (const p of people) {
    for (const v of p.visits) index.add(v.place, { who: p.id, verdict: v.verdict, at: v.visitDate });
    for (const s of p.saves) index.add(s, { who: p.id, saved: true });
  }
  const radius = opts.radiusKm ?? 25;
  const city = opts.city ? cityKey(opts.city) : "";
  const picks: TogetherPick[] = [];
  for (const g of index.groups) {
    const place = g.place;
    if (opts.kind && place.experience !== opts.kind) continue;
    const hasCoords = place.lat != null && place.lng != null;
    if (opts.here && hasCoords && km(opts.here, { lat: place.lat!, lng: place.lng! }) > radius) continue;
    if ((!opts.here || !hasCoords) && city && (!place.city || cityKey(place.city) !== city)) continue;

    const latest = new Map<string, { verdict: number; at: Date }>();
    const saved = new Set<string>();
    for (const m of g.items) {
      if (m.saved) saved.add(m.who);
      else if (m.verdict != null && m.at) {
        const cur = latest.get(m.who);
        if (!cur || m.at > cur.at) latest.set(m.who, { verdict: m.verdict, at: m.at });
      }
    }
    if ([...latest.values()].some((l) => l.verdict <= 2)) continue;
    const order = people.map((p) => p.id);
    const wants = order.filter((id) => saved.has(id) && !latest.has(id));
    const loved = order.filter((id) => (latest.get(id)?.verdict ?? 0) >= 4).map((id) => ({ id, verdict: latest.get(id)!.verdict }));
    if (wants.length === 0 && loved.length === 0) continue;

    const been = latest.size;
    let score = 3 * wants.length + loved.reduce((s, l) => s + (l.verdict === 5 ? 2.5 : 1.5), 0);
    if (been === 0) score += 1;
    if (wants.length + been === people.length) score += 1;
    if (been === people.length && loved.length < people.length) score -= 2;

    const parts: string[] = [];
    if (wants.length) parts.push(wantLine(wants, people, viewerId));
    if (loved.length) parts.push(loveLine(loved, people, viewerId));
    if (been === 0 && people.length > 1 && parts.length < 2) parts.push("None of you have been");
    picks.push({ place, why: parts.slice(0, 2).join(". ") + ".", wants, loved, been, score });
  }
  picks.sort((a, b) => b.score - a.score || b.wants.length - a.wants.length || a.place.name.localeCompare(b.place.name));
  return picks.slice(0, opts.max ?? 6);
}
