import { PlaceIndex, type MatchPlace } from "./placeMatch.js";
import { cityKey } from "./guide.js";
import type { Lang } from "./pushText.js";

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
  /** The language `why` is written in. English when left out. */
  lang?: Lang;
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

/** The same facts as the English lines, in the other languages. Lists of names go after a colon where a verb would need to know who they are. */
function whyIn(l: Exclude<Lang, "en">, wants: string[], loved: { id: string; verdict: number }[], been: number, people: TogetherPerson[], viewerId: string): string {
  const T = {
    es: { you: "tú", and: "y", want: "Con ganas de ir", love: "Lo recomiendan", obsessed: "Obsesión", back: "Volvería", youWant: "Quieres probarlo", youBack: "Tú volverías", youObsessed: "Es una de tus obsesiones", allWant: "Todo el grupo quiere probarlo", allLove: "Le encantó a todo el grupo", none: "Nadie del grupo ha ido todavía" },
    "pt-BR": { you: "você", and: "e", want: "Com vontade de ir", love: "Quem amou", obsessed: "Obsessão", back: "Voltaria", youWant: "Você quer experimentar", youBack: "Você voltaria", youObsessed: "É uma das suas obsessões", allWant: "Todo o grupo quer experimentar", allLove: "Todo o grupo amou", none: "Ninguém do grupo foi ainda" },
    "pt-PT": { you: "tu", and: "e", want: "Com vontade de ir", love: "Quem adorou", obsessed: "Obsessão", back: "Voltava lá", youWant: "Queres experimentar", youBack: "Tu voltavas lá", youObsessed: "É uma das tuas obsessões", allWant: "Todo o grupo quer experimentar", allLove: "Todo o grupo adorou", none: "Ainda ninguém do grupo lá foi" },
    pl: { you: "ty", and: "i", want: "Na liście życzeń", love: "Polecają", obsessed: "Obsesja", back: "Chętnie wróci", youWant: "Chcesz tu zajrzeć", youBack: "Chętnie tu wrócisz", youObsessed: "To jedna z twoich obsesji", allWant: "Cała grupa chce tu zajrzeć", allLove: "Poleca cała grupa", none: "Dla całej grupy to nowe miejsce" },
  }[l];
  const who = (ids: string[]) => {
    const all = [...ids.filter((id) => id !== viewerId).map((id) => first(people.find((p) => p.id === id)?.name ?? "")), ...(ids.includes(viewerId) ? [T.you] : [])];
    return all.length <= 1 ? all.join("") : `${all.slice(0, -1).join(", ")} ${T.and} ${all.at(-1)}`;
  };
  const everyone = (ids: string[]) => people.length > 1 && ids.length === people.length;
  const parts: string[] = [];
  if (wants.length) parts.push(everyone(wants) ? T.allWant : wants.length === 1 && wants[0] === viewerId ? T.youWant : `${T.want}: ${who(wants)}`);
  if (loved.length) {
    const ids = loved.map((x) => x.id), top = loved[0].verdict === 5;
    parts.push(everyone(ids) ? T.allLove : loved.length > 1 ? `${T.love}: ${who(ids)}`
      : ids[0] === viewerId ? (top ? T.youObsessed : T.youBack) : `${top ? T.obsessed : T.back}: ${who(ids)}`);
  }
  if (been === 0 && people.length > 1 && parts.length < 2) parts.push(T.none);
  return parts.join(". ") + ".";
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
    const lang = opts.lang ?? "en";
    const why = lang === "en" ? parts.slice(0, 2).join(". ") + "." : whyIn(lang, wants, loved, been, people, viewerId);
    picks.push({ place, why, wants, loved, been, score });
  }
  picks.sort((a, b) => b.score - a.score || b.wants.length - a.wants.length || a.place.name.localeCompare(b.place.name));
  return picks.slice(0, opts.max ?? 6);
}
