import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Prisma } from "@prisma/client";
import { Resvg } from "@resvg/resvg-js";
import { prisma } from "../prisma.js";
import { DEMO_EMAIL } from "./demoFriend.js";

/**
 * "Not shaving until 50,000 people have logged a place on Chili": the founder's public count (the /beard page).
 * The number is everyone who has logged at least one place, the founders included, without the demo friend.
 * The videos say the same number, so change the rule here and there together.
 */
export const BEARD_GOAL = 50_000;
/** Day 1, in Dubai, where the count started. BEARD_START=YYYY-MM-DD moves it. */
const START = /^\d{4}-\d{2}-\d{2}$/.test(process.env.BEARD_START ?? "") ? process.env.BEARD_START! : "2026-12-31";

/** Which day of the count it is, in Dubai (UTC+4, no summer time). Day 1 is the start day, and never less. */
export function beardDay(now = new Date()): number {
  const today = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate(), now.getUTCHours() + 4);
  const days = Math.floor((Math.floor(today / 86_400_000) * 86_400_000 - Date.parse(`${START}T00:00:00Z`)) / 86_400_000);
  return Math.max(1, days + 1);
}

let counted: { at: number; people: number } | null = null;
/** People who have logged at least one place. Asked of the database once a minute at most; the last answer stands if the database is away. */
export async function beardPeople(): Promise<number> {
  if (counted && Date.now() - counted.at < 60_000) return counted.people;
  try {
    const rows = await prisma.$queryRaw<{ n: number }[]>(Prisma.sql`
      SELECT COUNT(*)::int AS n FROM "User" u
      WHERE lower(u.email) <> ${DEMO_EMAIL} AND EXISTS (SELECT 1 FROM "VisitEntry" v WHERE v."userId" = u.id)`);
    counted = { at: Date.now(), people: rows[0]?.n ?? 0 };
  } catch (e) {
    console.warn("beard count:", (e as Error).message);
    if (!counted) return 0;
  }
  return counted.people;
}

export const beardShare = (people: number) => Math.min(1, Math.max(0, people / BEARD_GOAL));
export const say = (n: number) => n.toLocaleString("en-US");

const assets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets");
const FONT = path.join(assets, "bricolage-semibold.ttf");

/** The weekly photos, when there are any: assets/beard/week-1.jpg, week-2.jpg and so on. Newest first. */
export function beardPhotos(): { week: number; file: string }[] {
  const dir = path.join(assets, "beard");
  if (!fs.existsSync(dir)) return [];
  return fs.readdirSync(dir).flatMap((f) => { const m = /^week-(\d{1,3})\.jpg$/.exec(f); return m ? [{ week: Number(m[1]), file: f }] : []; })
    .sort((a, b) => b.week - a.week);
}
export const beardPhotoPath = (file: string) => (/^week-\d{1,3}\.jpg$/.test(file) ? path.join(assets, "beard", file) : null);

const pictures = new Map<string, Buffer>();
/** The picture a chat shows for the link: the day and the count. 800 x 420, redrawn only when either changes. */
export function beardPicture(day: number, people: number): Buffer {
  const id = `${day}|${people}`, had = pictures.get(id);
  if (had) return had;
  const W = 800, H = 420, bar = 688, done = Math.max(6, Math.round(bar * beardShare(people)));
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}">
<defs><radialGradient id="g" cx="50%" cy="0%" r="80%"><stop offset="0" stop-color="#5A1712"/><stop offset="1" stop-color="#0B0807"/></radialGradient>
<linearGradient id="e" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#FF8A5C"/><stop offset="1" stop-color="#F0433A"/></linearGradient></defs>
<rect width="${W}" height="${H}" fill="url(#g)"/>
<text x="56" y="84" font-family="Bricolage Grotesque" font-weight="600" font-size="30" fill="#FF9A6E">Day ${day} of not shaving</text>
<text x="56" y="196" font-family="Bricolage Grotesque" font-weight="600" font-size="104" fill="#F7EEE6">${say(people)}</text>
<text x="56" y="250" font-family="Bricolage Grotesque" font-weight="600" font-size="34" fill="#F7EEE6">of ${say(BEARD_GOAL)} people logging on Chili</text>
<rect x="56" y="292" width="${bar}" height="14" rx="7" fill="#F7EEE6" fill-opacity=".14"/>
<rect x="56" y="292" width="${done}" height="14" rx="7" fill="url(#e)"/>
<text x="56" y="366" font-family="Bricolage Grotesque" font-weight="600" font-size="26" fill="#F7EEE6" fill-opacity=".6">I shave when it gets there.</text>
</svg>`;
  const png = Buffer.from(new Resvg(svg, { font: { fontFiles: [FONT], loadSystemFonts: false, defaultFontFamily: "Bricolage Grotesque" } }).render().asPng());
  if (pictures.size > 50) pictures.clear();
  pictures.set(id, png);
  return png;
}
