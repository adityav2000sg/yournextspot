import { prisma } from "../prisma.js";
import { archetype, validTimeZone, type ArchVisit, type Archetype, type Kind } from "./archetype.js";
import { CARD_COLOURS, colourFor, hex } from "./cardColours.js";
import { env } from "../env.js";
import { brandKey } from "./placeMatch.js";
import { credsFrom, type Cred } from "./creds.js";
import type { Lang } from "./pushText.js";

const ORDER_KEYS = ["order", "The dish", "Your order", "Your poison"];

/**
 * Everything the eating type needs: this person's visits, with our tags for the places where we have them.
 * `timeZone` decides the weekday in "Usually out"; UTC when not known.
 */
export async function archetypeFor(userId: string, timeZone = "UTC", opts: { forOthers?: boolean; lang?: Lang } = {}): Promise<{ a: Archetype; spots: number; cities: number; creds: Cred[] }> {
  const visits = await prisma.visitEntry.findMany({
    // Seen by someone else (a friend's profile): "just me" visits don't count.
    where: { userId, ...(opts.forOthers ? { justMe: false } : {}) },
    select: { customCategory: true, moment: true, verdict: true, city: true, customArea: true, customName: true, applePlaceId: true, visitDate: true, answers: true, spot: { select: { name: true } } },
  });
  const ids = [...new Set(visits.map((v) => v.applePlaceId).filter((x): x is string => !!x))];
  const tags = new Map((await prisma.placeTag.findMany({ where: { key: { in: ids } } })).map((t) => [t.key, t]));
  const rows: ArchVisit[] = visits.map((v) => {
    const name = v.customName ?? v.spot?.name ?? "";
    const t = v.applePlaceId ? tags.get(v.applePlaceId) : undefined;
    const ans = (v.answers ?? {}) as Record<string, unknown>;
    const order = ORDER_KEYS.map((k) => ans[k]).find((x) => typeof x === "string" && x.trim()) as string | undefined;
    return {
      kind: (v.customCategory ?? "restaurant") as Kind, moment: v.moment ?? "", verdict: v.verdict ?? 0, city: v.city ?? "",
      area: v.customArea ?? "", place: `${(v.city ?? "").toLowerCase()}|${brandKey(name)}`, name, date: v.visitDate, order,
      ...(t ? { aesthetic: t.aesthetic, priceTier: t.priceTier, setting: t.setting, hiddenGem: t.vibes.includes("hidden-gem") } : {}),
    };
  });
  // What the best-of lists say about them, for the type's description (lib/creds.ts).
  const creds = credsFrom(visits.map((v) => ({ customName: v.customName ?? v.spot?.name ?? null, customCategory: v.customCategory, city: v.city, visitDate: v.visitDate })), opts.lang);
  return { a: archetype(rows, { timeZone }), spots: new Set(rows.map((r) => r.place)).size, cities: new Set(rows.map((r) => r.city).filter(Boolean)).size, creds };
}

/** The card for a type, as the app reads it: its finish's colours (hex) and the art for Passport's card. */
export function cardFor(typeKey: string) {
  const c = colourFor(typeKey);
  const key = typeKey in CARD_COLOURS ? typeKey : "loyalist";
  return {
    name: c.name, background: hex(c.bg), foreground: hex(c.fg), label: hex(c.label),
    art: `${env.publicWebBase}/brand/cards/${key}-wide@3x.png?v=3`,
    // The top of Passport: the type's C large at top right, engraved, for dark and light mode. The app fades the
    // bottom into the page.
    hero: `${env.publicWebBase}/brand/cards/${key}-hero@3x.jpg?v=3`,
    heroLight: `${env.publicWebBase}/brand/cards/${key}-herolight@3x.jpg?v=3`,
  };
}

/**
 * Which zone to read someone's week in: the ?tz the app sent (remembered on the account for next time, and for
 * friends viewing their type), else the one we remembered, else UTC.
 */
export async function timeZoneFor(userId: string, requested: unknown): Promise<string> {
  const tz = validTimeZone(requested);
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { timeZone: true } });
  if (tz && user && user.timeZone !== tz) {
    await prisma.user.update({ where: { id: userId }, data: { timeZone: tz } });
  }
  return tz ?? validTimeZone(user?.timeZone) ?? "UTC";
}
