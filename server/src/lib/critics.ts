import { GUIDE_ENTRIES, cityKey, guideEntriesFor, type GuideEntry } from "./guide.js";

/**
 * "You against the critics": which published best lists name each place you've been to. Only which list, never a
 * score: a list says a place is on it, not what it thought of your table. Pure (no database).
 *
 * Local favourites and Chili's own picks vouch for a pick, but they aren't critics, so they're left out.
 */
const isCritic = (e: GuideEntry) => !e.list.local && !e.list.id.startsWith("chili-picks");

/** Enough of a city's restaurants, cafés or bars named for "not on any list" to mean something there. */
const ENOUGH = 5;
const COVERED = (() => {
  const seen = new Map<string, Set<string>>();
  for (const e of GUIDE_ENTRIES) {
    if (!isCritic(e)) continue;
    const k = `${cityKey(e.city)}|${e.kind}`;
    const s = seen.get(k) ?? new Set<string>();
    seen.set(k, s.add(e.keys[0]));
  }
  return new Set([...seen].filter(([, s]) => s.size >= ENOUGH).map(([k]) => k));
})();

export type CriticPlace = { name: string; kind: string; city: string };
export type CriticAnswer = {
  /** The lists that name it, strongest first. One list in several parts counts once. */
  lists: { id: string; title: string }[];
  /** The lists know this city for this kind of place, so not being on one says something. */
  covered: boolean;
};

export function critics(p: CriticPlace): CriticAnswer {
  const groups = new Set<string>();
  const lists = guideEntriesFor(p.name, p.kind, p.city)
    .filter(isCritic)
    .sort((a, b) => b.list.weight - a.list.weight)
    .filter((e) => { const g = e.list.group ?? e.list.id; return !groups.has(g) && !!groups.add(g); })
    .map((e) => ({ id: e.list.id, title: e.list.label.replace(/^the /, "The ") }));
  return { lists, covered: COVERED.has(`${cityKey(p.city)}|${p.kind}`) };
}
