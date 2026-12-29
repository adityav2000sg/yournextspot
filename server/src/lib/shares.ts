import { prisma } from "../prisma.js";
import { Prisma } from "@prisma/client";
import { notOurs, sgDay } from "./growth.js";

/**
 * How many people share a card each week: a daily count, never who, what place or who it went to. It shares the first
 * open's table, under flows named "share-...". `first` is the phone saying it's this person's first share this week, so
 * people can be told apart from cards. Chili's editors aren't counted (routes/growth.ts).
 */
export const SHARE_WHAT = ["visit", "passport", "hottakes", "goal", "taste", "trip", "type", "other"] as const;
/** `sent` went to another app, `saved` stayed on the phone, `opened` is the weekly alert being tapped. */
export const SHARE_DID = ["sent", "saved", "opened"] as const;
export type ShareWhat = (typeof SHARE_WHAT)[number];
export type ShareDid = (typeof SHARE_DID)[number];

export async function countShare(what: ShareWhat, did: ShareDid, first: boolean, alert: boolean, day = sgDay()) {
  const flow = `share-${what}`;
  const steps: string[] = [did];
  if (did !== "opened" && first) steps.push("people");
  if (did === "sent" && alert) steps.push("alert");
  // The row is made first and then added to, so two phones at once on a new day can't trip over each other.
  await prisma.setupStepDay.createMany({ data: steps.map((step) => ({ day, flow, step })), skipDuplicates: true });
  await prisma.setupStepDay.updateMany({ where: { day, flow, step: { in: steps } }, data: { count: { increment: 1 } } });
}

/**
 * Monday to Sunday, Singapore time, this week last. `people` shared or saved a card, `active` opened Chili that week.
 * `alertOpened` tapped the weekly alert and `alertSent` then sent a card, so we can see if it's worth keeping.
 */
export type ShareWeek = {
  week: string; people: number; active: number; percent: number | null;
  sent: number; saved: number; alertOpened: number; alertSent: number; what: Record<string, number>;
};

export async function shareWeeks(weeks = 8, today = sgDay()): Promise<ShareWeek[]> {
  const [rows, active] = await Promise.all([
    prisma.$queryRaw<{ week: string; flow: string; step: string; n: number }[]>(Prisma.sql`
      SELECT to_char(date_trunc('week', day::date), 'YYYY-MM-DD') AS week, flow, step, SUM(count)::int AS n
      FROM "SetupStepDay"
      WHERE flow LIKE 'share-%' AND day::date >= date_trunc('week', ${today}::date)::date - ${(weeks - 1) * 7}::int AND day <= ${today}
      GROUP BY 1, 2, 3`),
    prisma.$queryRaw<{ week: string; n: number }[]>(Prisma.sql`
      SELECT to_char(date_trunc('week', a.day::date), 'YYYY-MM-DD') AS week, COUNT(DISTINCT a."userId")::int AS n
      FROM "ActiveDay" a JOIN "User" u ON u.id = a."userId"
      WHERE a.day::date >= date_trunc('week', ${today}::date)::date - ${(weeks - 1) * 7}::int AND a.day <= ${today} AND ${notOurs()}
      GROUP BY 1`),
  ]);
  const all = [...new Set([...rows, ...active].map((r) => r.week))].sort();
  return all.map((week) => {
    const mine = rows.filter((r) => r.week === week);
    const sum = (step: string) => mine.filter((r) => r.step === step).reduce((n, r) => n + r.n, 0);
    const people = sum("people"), opened = active.find((a) => a.week === week)?.n ?? 0;
    const what: Record<string, number> = {};
    for (const r of mine) if (r.step === "sent" || r.step === "saved") what[r.flow.slice(6)] = (what[r.flow.slice(6)] ?? 0) + r.n;
    return {
      week, people, active: opened, percent: opened ? Math.min(100, Math.round((people / opened) * 100)) : null,
      sent: sum("sent"), saved: sum("saved"), alertOpened: sum("opened"), alertSent: sum("alert"), what,
    };
  });
}

/** One line for the daily email. */
export function shareLine(weeks: ShareWeek[], today = sgDay()): string {
  const w = weeks.at(-1);
  const now = w && (Date.parse(today) - Date.parse(w.week)) / 86_400_000 < 7 ? w : null;
  if (!now || !now.people) return "Cards shared this week: none yet.";
  return `Cards shared this week (without us): ${now.people} ${now.people === 1 ? "person" : "people"}, ${now.sent + now.saved} cards${now.percent == null ? "" : `, ${now.percent}% of everyone who opened Chili`}.`;
}
