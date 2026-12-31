import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { Prisma } from "@prisma/client";

/**
 * "Your three": the places somebody named in setup, sent to friends as "my favourite places". It rides on their own
 * invite link (&t=TOKEN), so an app that has never heard of it still makes the two of them friends. Names, types and
 * areas only: never a date, a verdict or a note. Kept on the account (User.three), so it goes when the account does.
 */
const text = (max: number) => z.string().trim().max(max).transform((s) => s.replace(/[\u0000-\u001f\u007f]/g, " "));
export const threeBody = z.object({
  places: z.array(z.object({
    // No room for a web address: the page is ours, and so is anything it seems to say.
    name: text(80).refine((s) => s.length > 0 && !/:\/\/|\bwww\./i.test(s)),
    experience: z.enum(["restaurant", "coffee", "bar"]),
    cuisine: text(40).nullish(),
    area: text(60).nullish(),
    city: text(60).nullish(),
  })).min(1).max(3),
});
export type ThreePlace = z.infer<typeof threeBody>["places"][number];
type Three = { token: string; places: ThreePlace[] };

export const THREE_TOKEN = /^[A-Za-z0-9_-]{12}$/;

/** Saves them and gives the link's token: the same one each time, so a link already sent shows the newest three. */
export async function saveThree(userId: string, places: ThreePlace[]): Promise<string> {
  const now = (await prisma.user.findUnique({ where: { id: userId }, select: { three: true } }))?.three as Three | null | undefined;
  const token = now?.token ?? crypto.randomBytes(9).toString("base64url");
  await prisma.user.update({ where: { id: userId }, data: { three: { token, places } as Prisma.InputJsonValue } });
  return token;
}

/** What this link shows, or null: switched off, a wrong token, or somebody who never sent theirs. */
export async function threeOf(userId: string, token: unknown): Promise<ThreePlace[] | null> {
  if (!env.shareThree || typeof token !== "string" || !THREE_TOKEN.test(token)) return null;
  const t = (await prisma.user.findUnique({ where: { id: userId }, select: { three: true } }).catch(() => null))?.three as Three | null | undefined;
  return t?.token === token && t.places?.length ? t.places : null;
}

/** The city all of them are in, if it's one. */
export const threeCity = (places: ThreePlace[]): string | null => {
  const c = new Set(places.map((p) => p.city ?? ""));
  return c.size === 1 ? [...c][0] || null : null;
};

/** "Maya's favourite places in Singapore", "Chris's favourite place in Dubai". */
export function threeTitle(first: string | null, places: ThreePlace[]): string {
  const what = places.length === 1 ? "favourite place" : "favourite places";
  const city = threeCity(places);
  return `${first ? `${first}'s` : "A friend's"} ${what}${city ? ` in ${city}` : ""}`;
}

const KIND = { restaurant: "Restaurant", coffee: "Café", bar: "Bar" };
/** "Italian in Duxton", "Café in Tiong Bahru". With places in different cities, the city is said too. */
export function threeLine(p: ThreePlace, city: string | null): string {
  const where = [p.area, city ? null : p.city].filter((s, i, a) => s && a.indexOf(s) === i).join(", ");
  return `${p.cuisine || KIND[p.experience]}${where ? ` in ${where}` : ""}`;
}

// MARK: The picture under the link

const FONT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/bricolage-semibold.ttf");
const xml = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
export const THREE_LOOK = { restaurant: ["#D4384A", "#7E0F20"], coffee: ["#D59A35", "#7D4A06"], bar: ["#6BA02F", "#264A10"] } as const;
const cut = (s: string, n: number) => ([...s].length > n ? `${[...s].slice(0, n - 1).join("").trimEnd()}…` : s);
/** Our title font has Latin and Arabic letters (assets/OFL-plexsansarabic.txt). A name in any other alphabet would come out as empty boxes, so then there's no picture of it. */
export const drawable = (places: ThreePlace[], first: string | null) => [first ?? "", ...places.map((p) => p.name)].every((s) => /^[\u0020-\u024f\u2010-\u2027\u060c\u061b\u061f\u0621-\u063a\u0640-\u0652\u0660-\u0669\u0679\u067e\u0686\u0688\u0691\u0698\u06a9\u06af\u06ba\u06be\u06c1\u06cc\u06d2\u06f0-\u06f9]*$/.test(s));

const drawn = new Map<string, Buffer>();
export function threePicture(first: string | null, places: ThreePlace[]): Buffer {
  const id = JSON.stringify([first, places]);
  const had = drawn.get(id);
  if (had) return had;
  const W = 1200, H = 630, top = 178, gap = 16, h = (H - top - 48 - gap * (places.length - 1)) / places.length;
  const size = places.length === 1 ? 84 : 52;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}"><defs>${Object.entries(THREE_LOOK)
    .map(([k, [a, b]]) => `<linearGradient id="${k}" x1="1" y1="0" x2="0.4" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`).join("")}</defs>
<rect width="${W}" height="${H}" fill="#0B0807"/><g font-family="Bricolage Grotesque" font-weight="600" fill="#F7EEE6">
<text x="56" y="116" font-size="${threeTitle(first, places).length > 32 ? 52 : 62}">${xml(cut(threeTitle(first, places), 42))}</text>
${places.map((p, i) => {
    const y = top + i * (h + gap);
    return `<rect x="48" y="${y}" width="${W - 96}" height="${h}" rx="36" fill="url(#${p.experience})"/><text x="92" y="${y + h / 2 + size * 0.34}" font-size="${size}">${xml(cut(p.name, places.length === 1 ? 24 : 36))}</text>`;
  }).join("\n")}</g></svg>`;
  const png = Buffer.from(new Resvg(svg, { font: { fontFiles: [FONT], loadSystemFonts: false, defaultFontFamily: "Bricolage Grotesque" } }).render().asPng());
  if (drawn.size > 200) drawn.delete(drawn.keys().next().value!);
  drawn.set(id, png);
  return png;
}
