import type { Category } from "@prisma/client";
import { z } from "zod";
import { normName, type MatchPlace } from "./placeMatch.js";

/**
 * Shared visits ("outings"): the rules that don't need the database, so tests can load them.
 *
 * Shared between everyone who was there: the place, the day, who came, the photos and the bill.
 * Each person's own: their rating, rank, vibes, what they ordered and their note.
 */

export const MAX_TAGGED = 12;
export const MAX_GUESTS = 20;

/** An unused guest link (someone at the table who isn't on Chili) stops working after this long. */
export const GUEST_LINK_MS = 60 * 86_400_000;
export const guestLinkExpired = (l: { createdAt: Date }, now = Date.now()) => now - l.createdAt.getTime() > GUEST_LINK_MS;

/** One person's part of the bill: someone on Chili (userId) or a name. `value` is a % or an amount, by the mode. */
const partSchema = z.object({
  userId: z.string().min(1).max(40).optional(),
  name: z.string().trim().min(1).max(60).optional(),
  value: z.number().min(0).max(1e9).optional(),
});

export const billSchema = z.object({
  currency: z.string().trim().min(1).max(8),
  total: z.number().positive().max(1e9),
  mode: z.enum(["even", "percent", "amount"]),
  parts: z.array(partSchema).min(1).max(MAX_TAGGED + MAX_GUESTS + 1),
});
export type Bill = z.infer<typeof billSchema>;

const round2 = (n: number) => Math.round(n * 100) / 100;

/** Money with no cents to split into. "¥" is yen unless the place is in China, whose yuan has them. */
const WHOLE = new Set(["₩", "₫", "Rp", "JPY", "KRW", "VND", "IDR", "CLP", "ISK", "PYG", "UGX", "XAF", "XOF", "RWF", "KMF", "DJF", "GNF", "VUV", "XPF", "BIF"]);
export const wholeMoney = (currency: string, country?: string | null) => WHOLE.has(currency) || (currency === "¥" && country?.toUpperCase() !== "CN");
const money = (n: number) => (Number.isInteger(n) ? String(n) : n.toFixed(2));

/** Why a bill doesn't add up, in the app's voice, or null when it's fine. */
export function checkBill(b: Bill): string | null {
  if (b.parts.some((p) => !p.userId && !p.name)) return "Every share needs a person.";
  const ids = b.parts.map((p) => p.userId).filter(Boolean);
  if (new Set(ids).size !== ids.length) return "Someone's in the split twice.";
  if (b.mode === "even") return null;
  if (b.parts.some((p) => p.value === undefined)) return "Every share needs a number.";
  const sum = b.parts.reduce((s, p) => s + (p.value ?? 0), 0);
  if (b.mode === "percent") {
    return Math.abs(sum - 100) <= 0.5 ? null : `The shares come to ${round2(sum)}%, not 100%.`;
  }
  // Amounts: a cent of rounding per person is fine.
  return Math.abs(sum - b.total) <= 0.01 * b.parts.length ? null : `The shares come to ${money(round2(sum))}, not ${money(b.total)}.`;
}

export type Share = { userId?: string; name?: string; amount: number };

/**
 * What each person pays. Even and percent splits are worked out to the cent and the last person takes the leftover
 * cent, so the shares always add up to the total exactly.
 */
export function shares(b: Bill, country?: string | null): Share[] {
  // Yen split three ways is 333, 333 and 334, unless the total itself was typed with a fraction.
  const round = wholeMoney(b.currency, country) && Number.isInteger(b.total) ? Math.round : round2;
  const who = (p: Bill["parts"][number]) => ({ ...(p.userId ? { userId: p.userId } : {}), ...(p.name ? { name: p.name } : {}) });
  if (b.mode === "amount") return b.parts.map((p) => ({ ...who(p), amount: round2(p.value ?? 0) }));
  const each = b.parts.map((p) => round(b.mode === "even" ? b.total / b.parts.length : (b.total * (p.value ?? 0)) / 100));
  const off = round2(b.total - each.reduce((s, x) => s + x, 0));
  if (each.length) each[each.length - 1] = round2(each[each.length - 1] + off);
  return b.parts.map((p, i) => ({ ...who(p), amount: each[i] }));
}

/**
 * A typed-in name on the bill that has since joined through its guest link is that person, so the share is theirs.
 * Left alone when they already have a share of their own.
 */
export function claimShares(b: Bill, links: { name: string; claimedById: string | null }[]): Bill {
  const low = (x: string) => x.trim().toLowerCase();
  const taken = new Set(b.parts.map((p) => p.userId).filter(Boolean));
  return {
    ...b,
    parts: b.parts.map((p) => {
      const by = !p.userId && p.name ? links.find((l) => l.claimedById && low(l.name) === low(p.name!))?.claimedById : null;
      if (!by || taken.has(by)) return p;
      taken.add(by);
      return { userId: by, ...(p.value !== undefined ? { value: p.value } : {}) };
    }),
  };
}

/**
 * A share saved under a name that is somebody at the table by account is theirs: an older app (1.3.5) names whoever
 * logged the visit instead of saying who they are, and they saw "Ana" where "You" belongs. Left alone when two people
 * answer to that name, or when they already have a share.
 */
export function nameShares(b: Bill, people: { id: string; displayName: string | null }[]): Bill {
  const free = people.filter((p) => !b.parts.some((x) => x.userId === p.id));
  const taken = new Set<string>();
  const find = (name: string) => {
    const n = normName(name);
    if (!n) return undefined;
    const whole = free.filter((p) => normName(p.displayName ?? "") === n);
    const hits = whole.length ? whole : free.filter((p) => normName(p.displayName ?? "").split(" ")[0] === n);
    return hits.length === 1 && !taken.has(hits[0].id) ? hits[0].id : undefined;
  };
  return {
    ...b,
    parts: b.parts.map((p) => {
      const id = !p.userId && p.name ? find(p.name) : undefined;
      if (!id) return p;
      taken.add(id);
      return { userId: id, ...(p.value !== undefined ? { value: p.value } : {}) };
    }),
  };
}

/** The one push a tagged friend gets. Works for restaurants, cafés and bars alike. */
export function outingAlert(fromName: string | null | undefined, placeName: string): { title: string; body: string } {
  const who = (fromName ?? "").trim().split(/\s+/)[0] || "A friend";
  const place = placeName.trim().length > 40 ? `${placeName.trim().slice(0, 39)}…` : placeName.trim() || "a spot";
  return { title: `${who} logged ${place} with you`, body: "Were you there? Say yes, then rate it if you like." };
}

type DatedPlace = Pick<MatchPlace, "key" | "name" | "lat" | "lng"> & { applePlaceId?: string | null; visitDate: Date };

/** Enough of a place to tell whether two records mean the same one. */
type SpotRef = { key?: string; name?: string; lat?: number | null; lng?: number | null };

function metres(a: SpotRef, b: SpotRef) {
  if (a.lat == null || a.lng == null || b.lat == null || b.lng == null) return Infinity;
  const r = Math.PI / 180;
  const h = Math.sin(((b.lat - a.lat) * r) / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(((b.lng - a.lng) * r) / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

/**
 * The friend already logged this one themselves: the same venue (same Apple place, or the same name within 200 m)
 * within a day and a half either way, so time zones and late nights still line up.
 */
export function sameOuting(a: DatedPlace, b: DatedPlace): boolean {
  if (Math.abs(a.visitDate.getTime() - b.visitDate.getTime()) > 36 * 3_600_000) return false;
  const ka = a.applePlaceId ?? a.key;
  const kb = b.applePlaceId ?? b.key;
  if (ka && kb && ka === kb) return true;
  return normName(a.name) === normName(b.name) && metres(a, b) < 200;
}

export type MemberState = { userId: string; status: "invited" | "joined" | "declined" | "left" };

/**
 * Who's tagged now versus who the editor wants. New people must be the editor's friends (checked by the caller).
 * Untagging only takes off people who haven't joined: someone with their own rating keeps their record. Someone who
 * said no, or deleted theirs, isn't tagged again (no second push).
 */
export function reconcileTags(current: MemberState[], wanted: string[], editorId: string, takenOff?: string[]): { add: string[]; remove: string[] } {
  const want = new Set(wanted.filter((id) => id && id !== editorId));
  const have = new Map(current.map((m) => [m.userId, m.status]));
  const add = [...want].filter((id) => !have.has(id)).slice(0, Math.max(0, MAX_TAGGED - current.filter((m) => m.userId !== editorId).length));
  const remove = current.filter((m) => m.userId !== editorId && m.status === "invited" && !want.has(m.userId) && (!takenOff || takenOff.includes(m.userId))).map((m) => m.userId);
  return { add, remove };
}

/** The typed names after an edit: what was there, less who was taken off, then who's new. Somebody else's guest that the editor's app hadn't heard of stays. */
export function keepGuests(there: string[], sent: string[], off: string[]): string[] {
  const low = (s: string) => s.trim().toLowerCase();
  const listed = new Set(sent.map(low)), gone = new Set(off.map(low).filter((n) => !listed.has(n)));
  const out = there.filter((n) => !gone.has(low(n)));
  const have = new Set(out.map(low));
  for (const n of sent) if (!have.has(low(n))) { have.add(low(n)); out.push(n); }
  return out.slice(0, MAX_GUESTS);
}

/** JSON with keys in a fixed order, so a bill read back from Postgres (which reorders keys) compares equal. */
export function stableJson(v: unknown): string {
  if (Array.isArray(v)) return `[${v.map(stableJson).join(",")}]`;
  if (v && typeof v === "object") {
    return `{${Object.keys(v as object).filter((k) => (v as Record<string, unknown>)[k] !== undefined).sort()
      .map((k) => `${JSON.stringify(k)}:${stableJson((v as Record<string, unknown>)[k])}`).join(",")}}`;
  }
  return JSON.stringify(v ?? null);
}

export type SharedPart = "place" | "date" | "time" | "bill" | "who";

/** Which shared parts a save changed (the place, the day, the time of day), for "Priya changed the date". */
export function sharedChanges(
  outing: { place: SpotRef; visitDate: Date; moment: string | null },
  visit: SpotRef & { visitDate: Date; moment: string | null },
): SharedPart[] {
  const out: SharedPart[] = [];
  // The same spot under another id (someone linked a visit they'd logged from another search) isn't a new place.
  const alias = outing.place.key !== visit.key && normName(outing.place.name ?? "") === normName(visit.name ?? "") && metres(outing.place, visit) < 200;
  if (!alias && (outing.place.key !== visit.key || outing.place.name !== visit.name)) out.push("place");
  if (outing.visitDate.getTime() !== visit.visitDate.getTime()) out.push("date");
  if ((outing.moment ?? null) !== (visit.moment ?? null)) out.push("time");
  return out;
}

/** Did a save change a part everyone shares? */
export function sharedChanged(
  outing: { place: SpotRef; visitDate: Date; moment: string | null },
  visit: SpotRef & { visitDate: Date; moment: string | null },
): boolean {
  return sharedChanges(outing, visit).length > 0;
}

type PlaceFields = {
  customName: string | null; customCategory: Category | null; customCuisine: string | null; customArea: string | null;
  city: string | null; country: string | null; lat: number | null; lng: number | null; applePlaceId: string | null;
};

/**
 * What the others' records take from an edit: only the parts that changed. Moving the day never touches the place, and
 * what kind of place it is (café, restaurant, bar) decides whose ranking it's in, so it only comes along with a
 * different place. Before, changing the day turned a friend's café into a restaurant if your copy said so.
 */
export function spreadPatch(
  what: SharedPart[], oldKey: string | undefined, visit: PlaceFields & { visitDate: Date; moment: string | null },
): Partial<PlaceFields> & { visitDate?: Date; moment?: string | null } {
  return {
    ...(what.includes("date") ? { visitDate: visit.visitDate } : {}),
    ...(what.includes("time") ? { moment: visit.moment } : {}),
    ...(!what.includes("place") ? {} : oldKey && oldKey === visit.applePlaceId ? { customName: visit.customName } : {
      customName: visit.customName, customCategory: visit.customCategory, customCuisine: visit.customCuisine, customArea: visit.customArea,
      city: visit.city, country: visit.country, lat: visit.lat, lng: visit.lng, applePlaceId: visit.applePlaceId,
    }),
  };
}

/** The stored "what changed" back as a list, known parts only. */
export function editedParts(s: string | null | undefined): SharedPart[] {
  const known = new Set<SharedPart>(["place", "date", "time", "bill", "who"]);
  return (s ?? "").split(",").map((x) => x.trim()).filter((x): x is SharedPart => known.has(x as SharedPart));
}

/** A visit this old is a past one: linking it after the fact is quieter (one push per friend a day, not one per visit). */
export const PAST_VISIT_MS = 3 * 86_400_000;
export const isPastVisit = (visitDate: Date, now = Date.now()) => now - visitDate.getTime() > PAST_VISIT_MS;

/**
 * Which friend a name typed on an old visit ("Priya", "priya s", "Priya Shah") means: the whole name, or a first name
 * only one friend has. Null when it's nobody or could be two people: never a guess.
 */
export function friendForName(typed: string, friends: { id: string; displayName: string | null }[]): string | null {
  const t = normName(typed);
  if (!t) return null;
  const whole = friends.filter((f) => f.displayName && normName(f.displayName) === t);
  if (whole.length === 1) return whole[0].id;
  if (whole.length > 1) return null;
  const first = t.split(" ")[0];
  const byFirst = friends.filter((f) => f.displayName && normName(f.displayName).split(" ")[0] === first);
  if (byFirst.length !== 1) return null;
  // "Priya S" still means Priya Shah; "Priya Kumar" doesn't.
  const rest = t.split(" ").slice(1).join(" ");
  const theirs = normName(byFirst[0].displayName!).split(" ").slice(1).join(" ");
  return !rest || theirs.startsWith(rest) ? byFirst[0].id : null;
}

/**
 * The typed-in names on a shared visit that aren't someone already in it. Older apps sent a tagged friend's first
 * name ("Anousha") as a guest next to the friend herself, so the table showed her twice, once as "Not on Chili
 * yet". A guest whose name is a member's whole name, or a member's first name, is that member. Repeats go too.
 */
export function guestsBesides(guests: string[], people: { displayName: string | null }[]): string[] {
  const whole = new Set<string>();
  const firsts = new Set<string>();
  for (const p of people) {
    const n = normName(p.displayName ?? "");
    if (!n) continue;
    whole.add(n);
    firsts.add(n.split(" ")[0]);
  }
  const seen = new Set<string>();
  return guests.filter((g) => {
    const n = normName(g);
    if (!n || whole.has(n) || firsts.has(n)) return false;
    if (seen.has(n)) return false;
    seen.add(n);
    return true;
  });
}
