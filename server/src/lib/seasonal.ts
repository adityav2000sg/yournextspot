import { prisma } from "../prisma.js";
import { hasPush, pushToUser, type Alert } from "./push.js";

/**
 * Chili's once-a-year moments, sent hourly to whoever's local clock has reached them:
 * - N4 "hottakes-ready", 20 Dec at 7pm: Hot Takes are ready (people with at least 3 visits this year).
 * - N4 "hottakes-last", 28 Dec at 7pm: a last call for anyone who hasn't shared theirs (the card goes on 31 Dec).
 * - N16 "newyear", 1 Jan at 10am: the year starts fresh, with the crew's "Where should we go first?".
 * Each person gets each moment once (an AiUsage marker, like the Sunday digest). Pure helpers are exported for tests.
 */
export type MomentId = "hottakes-ready" | "hottakes-last" | "newyear";
export const MOMENTS: { id: MomentId; month: number; day: number; hour: number }[] = [
  { id: "hottakes-ready", month: 12, day: 20, hour: 19 },
  { id: "hottakes-last", month: 12, day: 28, hour: 19 },
  { id: "newyear", month: 1, day: 1, hour: 10 },
];
export const MIN_VISITS_FOR_HOT_TAKES = 3;

/** Local year, month, day and hour in that zone (Singapore when unknown). */
export function localParts(timeZone: string | null | undefined, at = new Date()): { year: number; month: number; day: number; hour: number } {
  const fmt = (tz: string) => new Intl.DateTimeFormat("en-GB", { timeZone: tz, year: "numeric", month: "numeric", day: "numeric", hour: "numeric", hourCycle: "h23" }).formatToParts(at);
  let parts;
  try { parts = fmt(timeZone || "Asia/Singapore"); } catch { parts = fmt("Asia/Singapore"); }
  const n = (t: string) => Number(parts.find((p) => p.type === t)?.value);
  return { year: n("year"), month: n("month"), day: n("day"), hour: n("hour") };
}

/** The moment due for this zone right now, if any. A moment is due from its hour until 23:59 that day, so a missed hour still sends. */
export function momentDue(timeZone: string | null | undefined, at = new Date()) {
  const p = localParts(timeZone, at);
  const m = MOMENTS.find((x) => x.month === p.month && x.day === p.day && p.hour >= x.hour && p.hour < 22);
  return m ? { ...m, year: p.year } : null;
}

const first = (crew: string) => crew.trim();

export function momentAlert(id: MomentId, year: number, crewName?: string | null): Alert {
  switch (id) {
    case "hottakes-ready":
      return { title: `Your ${year} Hot Takes are ready`, body: "Your year in restaurants, cafés and bars, served hot. Open it before it's gone on 31 December." };
    case "hottakes-last":
      return { title: "Three days left on your Hot Takes", body: `Your ${year} goes cold on 31 December. Share it while it's still hot.` };
    case "newyear":
      return {
        title: `Your ${year} starts now`,
        body: crewName
          ? `Fresh leaderboard, blank map. Where should ${first(crewName)} go first?`
          : "Fresh leaderboard, blank map. Where's your first spot of the year?",
      };
  }
}

export async function runMoments(now = new Date()): Promise<number> {
  if (!hasPush) return 0;
  const people = await prisma.user.findMany({
    where: { pushTokens: { some: {} } },
    select: { id: true, timeZone: true },
  });
  let sent = 0;
  for (const p of people) {
    const m = momentDue(p.timeZone, now);
    if (!m) continue;
    const day = `${m.year}-${String(m.month).padStart(2, "0")}-${String(m.day).padStart(2, "0")}`;
    const kind = `moment:${m.id}:${p.id}`;
    if (await prisma.aiUsage.findUnique({ where: { day_kind: { day, kind } } })) continue;

    let alert: Alert;
    let data: Record<string, string> | undefined;
    if (m.id === "newyear") {
      const crew = await prisma.crewMember.findFirst({
        where: { userId: p.id }, orderBy: { crew: { updatedAt: "desc" } }, select: { crew: { select: { id: true, name: true } } },
      });
      alert = momentAlert(m.id, m.year, crew?.crew.name);
      if (crew) data = { crewId: crew.crew.id };
    } else {
      const since = new Date(Date.UTC(m.year, 0, 1) - 14 * 3_600_000);
      const visits = await prisma.visitEntry.count({ where: { userId: p.id, visitDate: { gte: since } } });
      if (visits < MIN_VISITS_FOR_HOT_TAKES) continue;
      if (m.id === "hottakes-last" && (await prisma.hotTakesShare.findUnique({ where: { userId_year: { userId: p.id, year: m.year } } }))) continue;
      alert = momentAlert(m.id, m.year);
    }
    await prisma.aiUsage.upsert({ where: { day_kind: { day, kind } }, create: { day, kind, count: 1 }, update: { count: { increment: 1 } } });
    const kindTag = m.id === "newyear" ? "newyear" : "hottakes";
    if (await pushToUser(p.id, alert, { thread: kindTag, kind: kindTag, collapseId: `${m.id}-${m.year}`, data, anyPhone: true })) sent++;
  }
  return sent;
}

export function startMoments() {
  const run = () => runMoments().then((n) => { if (n) console.log(`Moments: sent ${n}.`); }).catch((e) => console.warn("Moments failed:", (e as Error).message));
  const first = 3_600_000 - (Date.now() % 3_600_000) + 240_000;
  setTimeout(() => { void run(); setInterval(run, 3_600_000).unref(); }, first).unref();
}
