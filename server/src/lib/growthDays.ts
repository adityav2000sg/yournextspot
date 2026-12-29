/** Pure helpers for lib/growth.ts (no database), so tests can load them. */
export const SOURCES = ["invite", "guest", "list", "guide", "city", "hottakes", "venue", "showdown", "clip", "appstore", "other"] as const;
export type Source = (typeof SOURCES)[number];
/** Sources where an existing person brought the new one in: these feed the viral factor. */
export const PERSON_SOURCES: Source[] = ["invite", "guest", "list", "guide", "hottakes", "showdown", "clip"];

export const cleanSource = (raw: unknown): Source | null =>
  typeof raw === "string" && (SOURCES as readonly string[]).includes(raw) ? (raw as Source) : null;

export const TZ = "Asia/Singapore";
export const DAY = 24 * 3_600_000;
/** YYYY-MM-DD in Singapore time. */
export const sgDay = (at = new Date()) => new Intl.DateTimeFormat("en-CA", { timeZone: TZ }).format(at);
/** The UTC instant a Singapore day ends (exclusive). */
export const sgDayEnd = (day: string) => new Date(Date.parse(`${day}T00:00:00+08:00`) + DAY);
export const addDays = (day: string, n: number) => sgDay(new Date(Date.parse(`${day}T12:00:00+08:00`) + n * DAY));

/** Viral factor: people brought in by someone, per person active in the same 30 days. Above 1, Chili grows by itself. */
export function kFactor(broughtIn: number, active: number): number | null {
  return active > 0 ? Math.round((broughtIn / active) * 100) / 100 : null;
}


/** The push a contact gets when someone they know joins (lib/contactsJoined.ts). */
export function joinedAlert(name: string): { title: string; body: string } {
  const first = name.trim().split(/\s+/)[0] || "Someone you know";
  return { title: `${first} just joined Chili`, body: "They're in your contacts. Add them and see where they've been eating." };
}
