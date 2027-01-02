import { Prisma } from "@prisma/client";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { appVersionStatus, newer } from "./appVersion.js";

/**
 * Everything that can be switched without an app update or a deploy, for the /switches page (routes/switches.ts).
 *
 * Until something is changed on the page, Railway's setting counts (or the app's own, for the ones the apps ask about).
 * A change is a row in SwitchChange, and the newest row for a name is its setting now. It's put straight into `env`, which
 * is where the rest of the server already looks, so nothing else has to know about this page.
 */
export type Value = boolean | number | string | string[];

export type Switch = {
  name: string;
  title: string;
  /** What it is, for somebody who has never seen it. */
  about: string;
  kind: "onoff" | "choice" | "countries" | "version";
  choices?: { value: number; label: string }[];
  /** What happens, said before it's done. */
  asks: (to: Value) => string;
  /** Null: fine. Otherwise why it can't be this. Also what a stored value has to pass. */
  wrong: (v: unknown) => string | null;
  /** Checked only when somebody changes it, not when it's read back. */
  refuse?: (v: Value) => string | null;
  get: () => Value;
  set: (v: Value) => void;
};

const yesNo = (v: unknown) => (typeof v === "boolean" ? null : "It can only be on or off.");
const onOff = (s: Omit<Switch, "kind" | "wrong" | "asks"> & { on: string; off: string }): Switch => {
  const { on, off, ...rest } = s;
  return { ...rest, kind: "onoff", wrong: yesNo, asks: (to) => (to ? on : off) };
};
type AppSwitch = keyof typeof env.appSwitches;
const inApp = (name: AppSwitch, s: { title: string; about: string; on: string; off: string }): Switch =>
  onOff({ name, ...s, get: () => env.appSwitches[name], set: (v) => { env.appSwitches[name] = v as boolean; } });

/** Apple's three letters, as CHATS_CLOSED_IN has them. */
export const COUNTRIES: Record<string, string> = {
  ARG: "Argentina", AUS: "Australia", AUT: "Austria", BHR: "Bahrain", BEL: "Belgium", BRA: "Brazil", CAN: "Canada", CHL: "Chile", COL: "Colombia",
  HRV: "Croatia", CZE: "Czechia", DNK: "Denmark", EGY: "Egypt", FIN: "Finland", FRA: "France", DEU: "Germany", GRC: "Greece", HKG: "Hong Kong",
  HUN: "Hungary", ISL: "Iceland", IND: "India", IDN: "Indonesia", IRL: "Ireland", ISR: "Israel", ITA: "Italy", JPN: "Japan", JOR: "Jordan",
  KWT: "Kuwait", LBN: "Lebanon", LUX: "Luxembourg", MYS: "Malaysia", MEX: "Mexico", MAR: "Morocco", NLD: "Netherlands", NZL: "New Zealand",
  NOR: "Norway", OMN: "Oman", PAK: "Pakistan", PER: "Peru", PHL: "Philippines", POL: "Poland", PRT: "Portugal", QAT: "Qatar", ROU: "Romania",
  SAU: "Saudi Arabia", SGP: "Singapore", ZAF: "South Africa", KOR: "South Korea", ESP: "Spain", LKA: "Sri Lanka", SWE: "Sweden",
  CHE: "Switzerland", TWN: "Taiwan", THA: "Thailand", TUR: "Türkiye", ARE: "United Arab Emirates", GBR: "United Kingdom", USA: "United States", VNM: "Vietnam",
};
const named = (codes: string[]) => codes.map((c) => COUNTRIES[c] ?? c).join(", ");
const open = (codes: string[]) => codes.filter((c) => c !== "NONE");

const often = (n: number) => (n === 0 ? "Never" : n === 1 ? "Every time the app opens" : `Every ${n}${n % 10 === 1 && n !== 11 ? "st" : n % 10 === 2 && n !== 12 ? "nd" : n % 10 === 3 && n !== 13 ? "rd" : "th"} time the app opens`);
const dollars = (n: number) => (n === 0 ? "Nothing" : `US$${n}`);
const choice = (values: number[], label: (n: number) => string) => values.map((value) => ({ value, label: label(value) }));

export const SWITCHES: Switch[] = [
  inApp("booking", {
    title: "Booking a table", about: "Asking Chili for a table, and the Book button's form for the day, time and people.",
    on: "Booking comes back the next time people open Chili.",
    off: "The Book button goes back to a plain list: their booking page, their number, their website. iPhones on 1.3.6 (81) and older don't read this switch, so booking stays there.",
  }),
  inApp("chats", {
    title: "Chats", about: "Chats between friends and in crews. On never opens chats in a country listed below.",
    on: "Chats open again for everyone outside the countries below. Everything people wrote is still there.",
    off: "Chats stop for everyone at once. Newer apps hide them. iPhones on 1.3.6 (81) still show the Chats row, but it's empty, friends show under \"Can't get chats yet\" with a note about the UK, and anyone sending a message reads \"Chats are off for now. Try again later.\" Nothing already written is lost.",
  }),
  inApp("pastPlaces", {
    title: "Places from old photos", about: "Picking your own photos so Chili can work out where you ate.",
    on: "It comes back the next time people open Chili.",
    off: "The way in is hidden the next time people open Chili. Visits already added stay. iPhones on 1.3.6 (81) and older don't read this switch.",
  }),
  inApp("trips", {
    title: "Planning trips", about: "Making a new trip and changing one. The Trips tab itself always stays.",
    on: "People can make and change trips again the next time they open Chili.",
    off: "The next time people open Chili, they can't make or change a trip. The page says \"Planning trips is off for now. We're fixing something. Trips you've already made are still here.\" iPhones on 1.3.6 (81) and older don't read this switch, and Android doesn't yet, so planning stays there.",
  }),
  inApp("pickForMe", {
    title: "Pick for me", about: "The button that picks one place for you and keeps it behind a door.",
    on: "The button comes back the next time people open Chili.",
    off: "The button goes the next time people open Chili. Find a spot still suggests places, and Pick with friends stays. iPhones on 1.3.6 (81) and older don't read this switch, and Android doesn't yet, so the button stays there.",
  }),
  inApp("siteDishes", {
    title: "Dishes from restaurants' websites", about: "Showing a menu read from the place's own website. Leave this off: in the December test most of the menus it read were wrong, and Apple doesn't allow switching on a feature it hasn't seen in review.",
    on: "Don't do this yet. Apple hasn't seen this feature in review, which breaks its rules, and most of the menus it read in December were wrong.",
    off: "People get the link to the menu, and their own photos of it.",
  }),
  onOff({
    name: "follows", title: "Following and public accounts", about: "Following someone without being friends, and accounts anyone can look at.",
    on: "Public accounts can be seen and followed again.",
    off: "Every account closes to anyone but friends at once, and the app hides following. Who follows whom is kept.",
    get: () => env.follows, set: (v) => { env.follows = v as boolean; },
  }),
  onOff({
    name: "sitePhotos", title: "Photos from restaurants' websites", about: "Showing a place's photo from its own website, with their name beside it.",
    on: "People see photos from places' own websites, except in countries ruled out in Railway.",
    off: "Those photos go the next time people open Chili.",
    get: () => env.sitePhotos, set: (v) => { env.sitePhotos = v as boolean; },
  }),
  onOff({
    name: "proBanner", title: "Pro card on Home", about: "The card about Chili Pro, for people who don't have it. Its words stay in Railway.",
    on: "People without Pro see the card on Home.", off: "The card goes from Home the next time people open Chili.",
    get: () => env.proBanner.on, set: (v) => { env.proBanner = { ...env.proBanner, on: v as boolean }; },
  }),
  {
    name: "proAskEvery", title: "How often Chili mentions Pro", about: "The message about Pro, or asking for a rating, as the app opens.", kind: "choice",
    choices: choice([1, 2, 3, 5, 10, 0], often),
    asks: (to) => (to === 0 ? "Chili stops mentioning Pro as it opens." : `People see it ${often(to as number).toLowerCase()}.`),
    wrong: (v) => (typeof v === "number" && Number.isInteger(v) && v >= 0 && v <= 9999 ? null : "Pick one from the list."),
    get: () => env.proAskEvery, set: (v) => { env.proAskEvery = v as number; },
  },
  {
    name: "askMonthlyUsd", title: "Most to spend on Ask Chili in a month", about: "Once it's spent, Ask still answers, but the phone reads the question itself until the 1st.", kind: "choice",
    choices: choice([5, 4, 3, 2, 1, 0], dollars),
    asks: (to) => (to === 0 ? "Ask stops using the paid AI now. The phone reads questions itself." : `Ask stops using the paid AI once this month has cost US$${to}.`),
    wrong: (v) => (typeof v === "number" && v >= 0 && v <= 5 ? null : "US$5 is the most you've agreed to."),
    get: () => env.askMonthlyUsd, set: (v) => { env.askMonthlyUsd = v as number; },
  },
  {
    name: "chatsClosedIn", title: "Countries without chats", about: "By the country of the App Store account. People visiting the UK are counted as well.", kind: "countries",
    asks: (to) => {
      const left = open(to as string[]);
      const uk = left.includes("GBR") ? "" : " You closed the UK on 30 December 2026 until its safety rules are met. The apps also keep the UK closed themselves, so opening it there needs an app update too.";
      return `${left.length ? `Chats are closed in: ${named(left)}.` : "Chats aren't closed in any country."}${uk}`;
    },
    wrong: (v) => (Array.isArray(v) && v.length <= 200 && v.every((c) => typeof c === "string" && /^[A-Z]{3,4}$/.test(c)) ? null : "Pick countries from the list."),
    refuse: (v) => ((v as string[]).every((c) => c in COUNTRIES || env.chatsClosedIn.includes(c)) ? null : "Pick countries from the list."),
    get: () => open(env.chatsClosedIn), set: (v) => { env.chatsClosedIn = [...(v as string[])]; },
  },
  onOff({
    name: "forceStoreUpdate", title: "Make everyone update", about: "Half an hour after a new version is on the App Store, older iPhone apps stop on one screen: \"Update Chili to keep going\". Android isn't affected.",
    on: "Everyone on an older iPhone version has to update before they can go on.",
    off: "Older versions keep working, and people update when they like.",
    get: () => env.forceStoreUpdate, set: (v) => { env.forceStoreUpdate = v as boolean; },
  }),
  {
    name: "minAppVersion", title: "Oldest iPhone version allowed", about: "For an emergency: shuts out versions older than this one, even when the switch above is off. Leave it empty otherwise.", kind: "version",
    asks: (to) => (to ? `Everyone on an iPhone version older than ${to} has to update before they can go on.` : "No version is shut out by number."),
    wrong: (v) => (typeof v === "string" && /^(\d{1,3}(\.\d{1,3}){1,2})?$/.test(v) ? null : "Write it like 1.3.6, or leave it empty."),
    // One nobody can get yet would lock everyone out.
    refuse: (v) => {
      if (!v) return null;
      const live = appVersionStatus().storeVersion;
      if (!live) return "Chili can't see the App Store's version right now. Try again in a few minutes.";
      return newer(v as string, live) ? `The App Store has ${live}, so nobody could update to ${v}.` : null;
    },
    get: () => env.minAppVersion, set: (v) => { env.minAppVersion = v as string; },
  },
];
const byName = new Map(SWITCHES.map((s) => [s.name, s]));

/** What Railway (or the app itself) says, as it was when the server started. */
const railway = new Map(SWITCHES.map((s) => [s.name, s.get()]));
export const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** In words, for the page and its list of changes. */
export function inWords(s: Switch, v: Value): string {
  if (s.kind === "onoff") return v ? "On" : "Off";
  if (s.kind === "choice") return s.choices!.find((c) => c.value === v)?.label ?? (s.name === "proAskEvery" ? often(v as number) : dollars(v as number));
  if (s.kind === "countries") return named(open(v as string[])) || "None";
  return (v as string) || "Any";
}

/** What the apps are told. Every value is true or false: an app ignores the whole answer otherwise. */
export const forApps = (): Record<AppSwitch, boolean> => ({ ...env.appSwitches });

type Row = { name: string; value: unknown; by: string; at: Date };
let now = new Map<string, Row>();
let asked = 0, applied = 0;

/** Reads the newest change of each and puts them into `env`. A slower, older read never undoes a newer one. */
export async function loadSwitches(): Promise<void> {
  const turn = ++asked;
  const rows = await prisma.switchChange.findMany({ distinct: ["name"], orderBy: [{ name: "asc" }, { id: "desc" }] });
  if (turn < applied) return;
  applied = turn;
  now = new Map(rows.map((r) => [r.name, r]));
  for (const s of SWITCHES) {
    const v = now.get(s.name)?.value;
    // A value this version doesn't understand is as if it wasn't there.
    s.set(v != null && !s.wrong(v) ? (v as Value) : railway.get(s.name)!);
  }
}

export async function startSwitches() {
  await loadSwitches().catch((e) => console.error("Switches couldn't be read, so Railway's settings count:", (e as Error).message));
  // During a deploy two servers run side by side for a moment, and only one of them hears about a change.
  setInterval(() => loadSwitches().catch((e) => console.warn("Switches not read again:", (e as Error).message)), 60_000).unref();
}

export type Seen = { s: Switch; value: Value; railway: Value; changed: { by: string; at: Date } | null };
export const switchesNow = (): Seen[] => SWITCHES.map((s) => {
  const r = now.get(s.name);
  return { s, value: s.get(), railway: railway.get(s.name)!, changed: r && r.value != null ? { by: r.by, at: r.at } : null };
});

export type Change = { name: string; title: string; from: string; to: string; back: boolean; by: string; at: Date };
export async function lastChanges(most = 30): Promise<Change[]> {
  const rows = await prisma.switchChange.findMany({ orderBy: { id: "desc" }, take: most });
  return rows.flatMap((r) => {
    const s = byName.get(r.name);
    if (!s) return [];
    const say = (v: unknown) => (v != null && !s.wrong(v) ? inWords(s, v as Value) : "?");
    const to = r.value ?? railway.get(r.name);
    return [{ name: r.name, title: s.title, from: say(r.was), to: say(to), back: r.value == null, by: r.by, at: r.at }];
  });
}

/**
 * Changes one. `value` null goes back to Railway's setting. `seen` is what the page was showing: if somebody else has
 * changed it since, nothing happens and they're told. Returns what went wrong, or null.
 */
export async function change(name: string, value: unknown, seen: unknown, by: string): Promise<string | null> {
  const s = byName.get(name);
  if (!s) return "That switch isn't there any more.";
  const why = value === null ? null : s.wrong(value) ?? s.refuse?.(value as Value) ?? null;
  if (why) return why;
  const stale = await prisma.$transaction(async (db) => {
    await db.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${`switch:${name}`}, 0))`;
    const last = await db.switchChange.findFirst({ where: { name }, orderBy: { id: "desc" } });
    const was = last?.value != null && !s.wrong(last.value) ? (last.value as Value) : railway.get(name)!;
    if (!same(was, seen)) return true;
    await db.switchChange.create({ data: { name, value: value === null ? Prisma.DbNull : (value as Prisma.InputJsonValue), was: was as Prisma.InputJsonValue, by } });
    return false;
  });
  await loadSwitches();
  return stale ? "Somebody changed this a moment ago. Look again." : null;
}
