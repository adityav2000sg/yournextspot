import { prisma } from "../prisma.js";
import { addDays, cohorts, firstWeeks, firstWeeksLine, kFactor, loggers, numbersFor, PERSON_SOURCES, sgDay, type Cohort, type DayNumbers, type Loggers } from "./growth.js";
import { shareLine, shareWeeks } from "./shares.js";
import { eatLine, eatNumbers } from "./eat.js";
import { habitLines, habitWeek } from "./habit.js";
import { sendAdminEmail } from "./email.js";
import { firstToday } from "./onceADay.js";

/**
 * N1 The growth dashboard, read every day without opening the app: at 09:00 Singapore time Chili's editors get
 * yesterday's numbers by email (new people by source, D1/D7/D30, the invite rate, top crashes) and one line on the
 * weakest number, which is what to build next. Counts only, never a name or a place.
 */
export const BARS = { d1: 0.4, d7: 0.33, d30: 0.2, k: 0.5 };

const pct = (x: number | null | undefined) => (x == null ? "not enough data yet" : `${Math.round(x * 100)}%`);

/** The latest cohort that has a value for each rate. */
export function latestRates(cs: Cohort[]): { d1: number | null; d7: number | null; d30: number | null } {
  const last = (k: "d1" | "d7" | "d30") => [...cs].reverse().find((c) => c[k] != null && c.size > 0)?.[k] ?? null;
  return { d1: last("d1"), d7: last("d7"), d30: last("d30") };
}

/** The number furthest under its bar, as a share of the bar, with what it means. Null when all are fine or unknown. */
export function weakest(r: { d1: number | null; d7: number | null; d30: number | null; k: number | null }): string | null {
  const gaps: [number, string][] = [];
  if (r.d1 != null && r.d1 < BARS.d1) gaps.push([(BARS.d1 - r.d1) / BARS.d1, `Day 1 is ${pct(r.d1)} (bar ${pct(BARS.d1)}): people don't come back after the first day. Fix the first 60 seconds and the first log.`]);
  if (r.d7 != null && r.d7 < BARS.d7) gaps.push([(BARS.d7 - r.d7) / BARS.d7, `Day 7 is ${pct(r.d7)} (bar ${pct(BARS.d7)}): the first week fades. Friends and reasons to open it again matter most.`]);
  if (r.d30 != null && r.d30 < BARS.d30) gaps.push([(BARS.d30 - r.d30) / BARS.d30, `Day 30 is ${pct(r.d30)} (bar ${pct(BARS.d30)}): habits aren't forming. Friends are the lever so far: people with two or more keep logging, people with none don't.`]);
  if (r.k != null && r.k < BARS.k) gaps.push([(BARS.k - r.k) / BARS.k, `The invite rate is ${r.k} (bar ${BARS.k}): people stay but don't bring friends. Push sharing and invites.`]);
  gaps.sort((a, b) => b[0] - a[0]);
  return gaps[0]?.[1] ?? null;
}

export function composeDaily(n: DayNumbers, rates: { d1: number | null; d7: number | null; d30: number | null }, k: number | null, crashes: { signature: string; count: number }[], log?: Loggers, shares?: string): { subject: string; text: string } {
  const sources = Object.entries(n.bySource).sort((a, b) => b[1] - a[1]).map(([s, c]) => `${s} ${c}`).join(", ") || "none";
  const lines = [
    `Chili on ${n.day} (Singapore time)`,
    "",
    `New people: ${n.newUsers} (from: ${sources}). Everyone: ${n.users}.`,
    `Opened Chili: ${n.dau} that day, ${n.wau} this week, ${n.mau} this month.`,
    `Visits logged: ${n.newVisits} (all time ${n.visits}). Friendships: ${n.friendships}.`,
    ...(log ? [`People who log (without us): ${log.week} in the last 7 days. Of ${log.people} accounts, ${log.ever} have logged and ${log.again} logged on a second day.`] : []),
    ...(shares ? [shares] : []),
    `Coming back: day 1 ${pct(rates.d1)}, day 7 ${pct(rates.d7)}, day 30 ${pct(rates.d30)}.`,
    `Invite rate (people brought in per active person, 30 days): ${k ?? "not enough data yet"}.`,
    crashes.length ? `Top crashes this week: ${crashes.slice(0, 3).map((c) => `${c.signature} (${c.count})`).join("; ")}.` : "No crashes reported this week.",
    "",
    `Build next: ${weakest({ ...rates, k }) ?? "nothing is under its bar. Keep going."}`,
  ];
  return { subject: `Chili ${n.day}: ${n.newUsers} new, ${n.dau} active`, text: lines.join("\n") };
}

export async function sendDailyNumbers(now = new Date()) {
  const day = addDays(sgDay(now), -1);
  const since30 = new Date(now.getTime() - 30 * 86_400_000);
  const since7 = new Date(now.getTime() - 7 * 86_400_000);
  const [n, cs, broughtIn, crashes, log, shares, eat, first, habit] = await Promise.all([
    numbersFor(day),
    cohorts(12),
    prisma.user.count({ where: { createdAt: { gte: since30 }, source: { in: PERSON_SOURCES } } }),
    prisma.appDiagnostic.groupBy({ by: ["signature"], where: { createdAt: { gte: since7 }, kind: "crash" }, _count: { _all: true }, orderBy: { _count: { signature: "desc" } }, take: 3 }).catch(() => []),
    loggers(),
    shareWeeks(1, day),
    eatNumbers(1, day),
    firstWeeks().catch(() => undefined),
    habitWeek().catch(() => undefined),
  ]);
  const mail = composeDaily(n, latestRates(cs), kFactor(broughtIn, n.mau), crashes.map((c) => ({ signature: c.signature, count: c._count._all })), log, [firstWeeksLine(first), habitLines(habit), shareLine(shares, day), eatLine(eat)].filter(Boolean).join("\n"));
  await sendAdminEmail(mail.subject, mail.text);
}

export function startDailyNumbers() {
  let lastDay = "";
  setInterval(() => {
    const sg = new Date(Date.now() + 8 * 3_600_000);
    const day = sg.toISOString().slice(0, 10);
    if (sg.getUTCHours() !== 9 || lastDay === day) return;
    lastDay = day;
    firstToday("numbers", day).then((yes) => (yes ? sendDailyNumbers() : undefined)).catch((e) => console.warn("Daily numbers failed:", (e as Error).message));
  }, 5 * 60_000).unref();
}
