import { z } from "zod";

/**
 * Request shapes for the native app's visits and lists. The app throws away a visit the server rejects, so a
 * field that's merely too long is cut to size, never refused. Self-contained so tests can load it.
 */

/** Cuts a string to at most n UTF-16 units without splitting an emoji's surrogate pair (Postgres JSON refuses half of one). */
export function clip(s: string, n: number): string {
  if (s.length <= n) return s;
  const out = s.slice(0, n);
  return /[\uD800-\uDBFF]$/.test(out) ? out.slice(0, -1) : out;
}

const text = (n: number) => z.string().transform((s) => clip(s, n));
const trimmed = (n: number) => z.string().trim().transform((s) => clip(s, n));

/**
 * A visit date: a full ISO timestamp, or a plain yyyy-MM-dd day, stored at 12:00 UTC so it stays the same day in
 * every time zone. Null for dates that don't exist (2026-13-01, 2026-02-30).
 */
export function parseVisitDate(s: string): Date | null {
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    const d = new Date(`${s}T12:00:00.000Z`);
    return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === s ? d : null;
  }
  const d = new Date(s);
  return Number.isFinite(d.getTime()) ? d : null;
}

const visitDate = z
  .string()
  .datetime({ offset: true })
  .or(z.string().regex(/^\d{4}-\d{2}-\d{2}$/))
  .transform((s, ctx) => {
    const d = parseVisitDate(s);
    if (!d) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Not a real date" });
      return z.NEVER;
    }
    return d;
  });

export const MAX_ANSWERS = 20;
export const MAX_LIST_ITEMS = 5000;

export const placeSchema = z.object({
  key: z.string().min(1).transform((s) => clip(s, 200)),
  name: z.string().trim().min(1).transform((s) => clip(s, 160)),
  experience: z.enum(["restaurant", "coffee", "bar"]),
  cuisine: trimmed(100).nullable().optional(),
  area: trimmed(100).nullable().optional(),
  city: trimmed(100).nullable().optional(),
  country: trimmed(3).nullable().optional(),
  lat: z.number().min(-90).max(90).nullable().optional(),
  lng: z.number().min(-180).max(180).nullable().optional(),
  applePlaceId: text(260).nullable().optional(),
});

export const visitSchema = z.object({
  place: placeSchema,
  visitDate,
  verdict: z.number().int().min(1).max(5),
  rank: z.number().int().min(1).max(100000).nullable().optional(),
  moment: text(40).nullable().optional(),
  vibes: z.array(z.string()).default([]).transform((xs) => xs.slice(0, 20).map((x) => clip(x, 40))),
  // Question → answer. At most 20 of them, each answer up to 4,000 characters.
  answers: z
    .record(z.string(), z.string())
    .default({})
    .transform((a) => Object.fromEntries(Object.entries(a).slice(0, MAX_ANSWERS).map(([k, v]) => [clip(k, 60), clip(v, 4000)]))),
  withNames: z.array(z.string()).default([]).transform((xs) => xs.slice(0, 20).map((x) => clip(x, 60))),
  note: text(4000).nullable().optional(),
  // A shared visit: an id joins it (once you're tagged), null leaves it, left out changes nothing (older apps).
  outingId: z.string().min(1).max(40).nullable().optional(),
  // "Just me": hidden from everyone else. Left out keeps what it was, so an older app's edit can't expose a visit.
  justMe: z.boolean().optional(),
  // After 1.3.6: saved on a form that says everyone on a shared visit sees all of it. Once said, it stays.
  openTable: z.boolean().optional(),
  // From 1.3.6: the app tidied the place (its area, city or kind) by itself. Only that is taken: the rest of the copy it
  // was done on may be older than what another device saved.
  placeOnly: z.boolean().optional(),
  // From 1.3.6: what was edited, as this app knows it. Only those are taken when the visit is here already: the rest of
  // the copy may be older than what another device saved. `answers` goes by question, `withNames` by who was added or
  // taken off since `baseNames`. Left out (older apps), the whole visit is taken.
  changed: z.array(z.string().max(40)).max(20).optional(),
  changedAnswers: z.array(z.string().transform((x) => clip(x, 60))).max(200).optional(),
  baseNames: z.array(z.string().transform((x) => clip(x, 60))).max(200).optional(),
});

export const listSchema = z.object({
  name: z.string().trim().min(1).transform((s) => clip(s, 80)),
  emoji: text(16).nullable().optional(),
  items: z
    .array(z.object({ placeKey: z.string().min(1).transform((s) => clip(s, 200)), place: placeSchema }))
    .transform((xs) => xs.slice(0, MAX_LIST_ITEMS)),
  // G2: a public "Steal my list" page. Omitted = unchanged (older apps).
  shared: z.boolean().optional(),
  // R2: friends who can edit it. Omitted = unchanged. Owner only.
  collaboratorIds: z.array(z.string().max(100)).max(20).optional(),
  // The `version` this edit started from (GET /lists). On a list with collaborators, a stale one gets 409 + the list.
  baseVersion: z.number().optional(),
  // From 1.3.6: the same check on a list only you edit (the Hit list too), since your other phone may have changed it.
  checkVersion: z.boolean().optional(),
});

export type VisitInput = z.infer<typeof visitSchema>;

/** A ranking's order: each kind's place keys, best first. A key listed twice counts once, where it's highest. */
const order = z.array(text(260)).max(20_000).default([]).transform((ids) => [...new Set(ids)]);
export const rankingsSchema = z.object({ rankings: z.object({ restaurant: order, coffee: order, bar: order }) });
export type ListInput = z.infer<typeof listSchema>;
