import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";
import { prisma } from "../prisma.js";
import { TYPES, type Kind } from "./archetype.js";
import { CARD_2 } from "./cardColours2.js";
import { sgDay } from "./growthDays.js";

/**
 * An eating type for someone who doesn't have Chili yet (the /type page): they name three places they love and say,
 * in one tap each, what keeps them going back. It is a first read, not the app's rule (lib/archetype.ts needs visits
 * over time), and the page says so. The places are looked up as they type (lib/webPlaces.ts) and never stored; working out the type takes only each
 * place's kind, reason and country.
 */
export const WEB_KINDS: { key: Kind; label: string }[] = [
  { key: "restaurant", label: "Restaurant" },
  { key: "coffee", label: "Café" },
  { key: "bar", label: "Bar" },
];

export const WEB_WHYS = [
  { key: "food", label: "The food or drinks" },
  { key: "room", label: "How it looks" },
  { key: "back", label: "I always go back" },
  { key: "secret", label: "Not many people know it" },
  { key: "late", label: "It's open late" },
  { key: "cheap", label: "It's cheap and good" },
  { key: "mornings", label: "Weekend breakfast" },
  { key: "trip", label: "Found it on a trip" },
] as const;
export type WebWhy = (typeof WEB_WHYS)[number]["key"];
/** `country` is where the place is, as the map names it: only used to see whether the three are in one country. */
export type WebPick = { kind: Kind; why: WebWhy; country?: string };

const WHY_TYPE: Record<WebWhy, string> = {
  food: "connoisseur", room: "aesthete", back: "loyalist", secret: "gem", late: "night", cheap: "street", mornings: "brunch", trip: "globetrotter",
};

/**
 * Why this page gave the type, in plain words: each is true of any three places that lead to it. The app's own lines
 * (TYPES[key].line) are not used here. Written to "you"; a friend opening the link reads "they".
 */
const WEB_LINES: Record<string, string> = {
  night: "You love places that stay open late.",
  brunch: "You love a long weekend breakfast.",
  ritual: "Your weekend mornings start at a café.",
  cafe: "You love cafés more than anywhere else.",
  cocktail: "You love a good bar more than anywhere else.",
  aesthete: "You pick places for how they look.",
  connoisseur: "You pick places for the food and drinks.",
  street: "You love places that are cheap and good.",
  gem: "You love places that not many people know.",
  explorer: "You love restaurants, cafés and bars the same.",
  globetrotter: "You find places you love when you travel.",
  loyalist: "When you love a place, you keep going back.",
  enthusiast: "You love restaurants, for all sorts of reasons.",
};
export function webLine(key: string, friend = false): string {
  const line = WEB_LINES[key] ?? "";
  return friend ? line.replace(/\bYour\b/g, "Their").replace(/\bYou\b/g, "They").replace(/\byou\b/g, "they") : line;
}

/** The types this page can show a card for: every eating type with a card, never First Edition. */
export const webTypeKeys = Object.keys(TYPES).filter((k) => Object.hasOwn(CARD_2, k));

export function validPicks(x: unknown): WebPick[] | null {
  if (!Array.isArray(x) || x.length !== 3) return null;
  const out: WebPick[] = [];
  for (const p of x) {
    const kind = WEB_KINDS.find((k) => k.key === p?.kind)?.key;
    const why = WEB_WHYS.find((w) => w.key === p?.why)?.key;
    if (!kind || !why) return null;
    const country = typeof p.country === "string" ? p.country.trim().toLowerCase().slice(0, 60) : "";
    out.push({ kind, why, ...(country ? { country } : {}) });
  }
  return out;
}

/**
 * The reason they gave counts for three, the kind of place for two (a restaurant for one, since most places are).
 * Three different kinds for three different reasons make an explorer. On a tie the earlier place wins: the first one
 * they thought of. Places in two countries lean towards a globetrotter, in three they make one. The Tough Critic, The Enthusiast and The Newcomer need verdicts or a history, so they only come
 * from the app.
 */
export function typeFromThree(picks: WebPick[]): string {
  const score = new Map<string, number>();
  const first = new Map<string, number>();
  const add = (key: string, n: number, at: number) => {
    score.set(key, (score.get(key) ?? 0) + n);
    if (!first.has(key)) first.set(key, at);
  };
  picks.forEach((p, i) => {
    // A café on weekend mornings is a ritual, not a brunch.
    add(p.why === "mornings" && p.kind === "coffee" ? "ritual" : WHY_TYPE[p.why], 3, i);
    add(p.kind === "coffee" ? "cafe" : p.kind === "bar" ? "cocktail" : "enthusiast", p.kind === "restaurant" ? 1 : 2, i);
  });
  if (new Set(picks.map((p) => p.kind)).size === 3) add("explorer", new Set(picks.map((p) => p.why)).size === 3 ? 4 : 2, 3);
  const countries = new Set(picks.map((p) => p.country).filter(Boolean)).size;
  if (countries >= 2) add("globetrotter", countries === 3 ? 7 : 2, 3);
  let best = "enthusiast";
  let top = -1;
  for (const [key, n] of score) {
    if (n > top || (n === top && first.get(key)! < first.get(best)!)) {
      best = key;
      top = n;
    }
  }
  return best;
}

/** How far people get: a count per day and step, nothing about who. Kept beside the first open's counts. */
export const WEB_TYPE_STEPS = ["open", "done", "share", "save", "store", "friend"] as const;
export type WebTypeStep = (typeof WEB_TYPE_STEPS)[number];
const FLOW = "web-type";

export async function countWebType(step: WebTypeStep, day = sgDay()) {
  await prisma.setupStepDay.upsert({
    where: { day_flow_step: { day, flow: FLOW, step } },
    create: { day, flow: FLOW, step, count: 1 },
    update: { count: { increment: 1 } },
  });
}

export async function webTypeFunnel(days = 30) {
  const since = sgDay(new Date(Date.now() - days * 86_400_000));
  const rows = await prisma.setupStepDay.groupBy({ by: ["step"], where: { flow: FLOW, day: { gt: since } }, _sum: { count: true } });
  return WEB_TYPE_STEPS.map((step) => ({ step, count: rows.find((r) => r.step === step)?._sum.count ?? 0 }));
}

const assets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets");
const FONT = path.join(assets, "bricolage-semibold.ttf");
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
const previews = new Map<string, Buffer>();

/**
 * The picture a chat shows for a type's link: the type's own card art on its own colour, with its name. 800 x 420,
 * small enough for WhatsApp, which drops previews over about 300 KB. Drawn once per type.
 */
export function typePreview(key: string): Buffer | null {
  if (!webTypeKeys.includes(key)) return null;
  const words = TYPES[key].title.split(" ");
  // "The" on its own line, then the name: two short lines read at a glance in a chat.
  return preview(key, key, "My eating type", [words[0], words.slice(1).join(" ")], "What's yours?");
}

/** The picture for the page's own link, before anyone has a type. */
export const askPreview = () => preview("ask", "street", "Search for three places you love", ["What's your", "eating type?"], "No app needed");

function preview(id: string, art: string, top: string, lines: string[], bottom: string): Buffer | null {
  const had = previews.get(id);
  if (had) return had;
  const file = path.join(assets, "pass/cards-2", `${art}-poster@2x.png`);
  if (!fs.existsSync(file)) return null;
  const c = CARD_2[art];
  const rgb = (x: readonly number[]) => `rgb(${x.join(",")})`;
  const W = 800, H = 420, artH = 520, artW = Math.round((artH * 358) / 448);
  const size = Math.max(...lines.map((l) => l.length)) > 14 ? 54 : 64;
  // The art runs to the right edge and fades into the card's colour on the left, so no edge of it shows.
  const artX = W - artW;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}">
<defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="${artX}" y1="0" x2="${artX + 150}" y2="0"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#fff"/></linearGradient>
<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="${W}" height="${H}"><rect x="${artX}" y="0" width="${artW}" height="${H}" fill="url(#g)"/></mask></defs>
<rect width="${W}" height="${H}" fill="${rgb(c.bg)}"/>
<image mask="url(#m)" xlink:href="data:image/png;base64,${fs.readFileSync(file).toString("base64")}" x="${artX}" y="${(H - artH) / 2 - 18}" width="${artW}" height="${artH}"/>
<text x="56" y="92" font-family="Bricolage Grotesque" font-weight="600" font-size="30" fill="${rgb(c.label)}">${esc(top)}</text>
${lines.map((l, i) => `<text x="56" y="${222 + i * (size + 6)}" font-family="Bricolage Grotesque" font-weight="600" font-size="${size}" fill="${rgb(c.fg)}">${esc(l)}</text>`).join("\n")}
<text x="56" y="366" font-family="Bricolage Grotesque" font-weight="600" font-size="30" fill="${rgb(c.label)}">${esc(bottom)}</text>
</svg>`;
  const png = Buffer.from(new Resvg(svg, { font: { fontFiles: [FONT], loadSystemFonts: false, defaultFontFamily: "Bricolage Grotesque" } }).render().asPng());
  previews.set(id, png);
  return png;
}
