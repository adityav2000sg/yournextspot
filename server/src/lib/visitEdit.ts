/**
 * An edited visit, one field at a time. Every phone keeps its own copy, and a phone that hadn't heard of the other one's
 * change used to put its whole older copy back over it: the new rating, note or names were gone.
 */
const FIELDS: Record<string, string[]> = {
  place: ["customName", "customCategory", "customCuisine", "customArea", "city", "country", "lat", "lng", "applePlaceId"],
  visitDate: ["visitDate"],
  verdict: ["verdict", "rating", "wouldReturn"],
  rank: ["rank"],
  moment: ["moment"],
  vibes: ["vibes"],
  note: ["note"],
  justMe: ["justMe"],
};

const low = (s: string) => s.trim().toLowerCase();

/** The part of `data` that was changed, with answers and names put onto what's in `now`. */
export function pickEdit<T extends { answers: Record<string, string>; withNames: string[] }>(
  data: T, now: { answers: unknown; withNames: string[] }, edit: { changed: string[]; changedAnswers?: string[]; baseNames?: string[] },
): Partial<T> {
  const out: Record<string, unknown> = {};
  for (const f of edit.changed) for (const k of FIELDS[f] ?? []) if (k in data) out[k] = (data as Record<string, unknown>)[k];
  if (edit.changedAnswers?.length) {
    const answers = { ...((now.answers ?? {}) as Record<string, string>) };
    // Your part and the table's total are one thing: with only one of them new, the app takes your part for an amount you
    // typed yourself, and it stops following the bill.
    const cost = ["cost", "costTable"];
    const keys = edit.changedAnswers.some((k) => cost.includes(k)) ? new Set([...edit.changedAnswers, ...cost]) : edit.changedAnswers;
    for (const k of keys) {
      if (k in data.answers) answers[k] = data.answers[k];
      else delete answers[k];
    }
    out.answers = answers;
  }
  if (edit.changed.includes("withNames")) {
    if (!edit.baseNames) out.withNames = data.withNames;
    else {
      const sent = new Set(data.withNames.map(low)), base = new Set(edit.baseNames.map(low));
      const kept = now.withNames.filter((n) => sent.has(low(n)) || !base.has(low(n)));
      const have = new Set(kept.map(low));
      out.withNames = [...kept, ...data.withNames.filter((n) => !base.has(low(n)) && !have.has(low(n)))].slice(0, 20);
    }
  }
  return out as Partial<T>;
}
