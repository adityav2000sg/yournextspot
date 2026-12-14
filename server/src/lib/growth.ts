import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";

/**
 * Chili's own growth record, for the admin screen and the founder story: one GrowthDay row per Singapore day, kept
 * forever, plus where people came from (User.source) and who opened the app each day (ActiveDay). Counts only:
 * no names, emails or places ever leave this file.
 */
import { SOURCES, PERSON_SOURCES, cleanSource, sgDay, sgDayEnd, addDays, kFactor, TZ, DAY, type Source } from "./growthDays.js";
export { SOURCES, PERSON_SOURCES, cleanSource, sgDay, sgDayEnd, addDays, kFactor, type Source };

/** Records that someone opened Chili today. Fire and forget. */
export function markActive(userId: string) {
  prisma.activeDay.createMany({ data: [{ userId, day: sgDay() }], skipDuplicates: true }).catch(() => {});
}

export type DayNumbers = {
  day: string; users: number; newUsers: number; dau: number; wau: number; mau: number;
  visits: number; newVisits: number; friendships: number; bySource: Record<string, number>;
};

/** Everything as it stood at the end of `day`, so past days can be rebuilt as well as today. */
export async function numbersFor(day: string): Promise<DayNumbers> {
  const end = sgDayEnd(day);
  const start = new Date(end.getTime() - DAY);
  const [users, newUsers, visits, newVisits, friendships, sources, act] = await Promise.all([
    prisma.user.count({ where: { createdAt: { lt: end } } }),
    prisma.user.count({ where: { createdAt: { gte: start, lt: end } } }),
    prisma.visitEntry.count({ where: { createdAt: { lt: end } } }),
    prisma.visitEntry.count({ where: { createdAt: { gte: start, lt: end } } }),
    prisma.friendship.count({ where: { status: "accepted", createdAt: { lt: end } } }),
    prisma.user.groupBy({ by: ["source"], where: { createdAt: { gte: start, lt: end } }, _count: { _all: true } }),
    // Active = opened the app that day (ActiveDay) or saved a visit that day (covers the days before ActiveDay existed).
    prisma.$queryRaw<{ dau: number; wau: number; mau: number }[]>(Prisma.sql`
      WITH seen AS (
        SELECT "userId", day FROM "ActiveDay" WHERE day > ${addDays(day, -30)} AND day <= ${day}
        UNION
        SELECT "userId", to_char("createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${TZ}, 'YYYY-MM-DD') AS day
        FROM "VisitEntry" WHERE "createdAt" >= ${new Date(end.getTime() - 30 * DAY)} AND "createdAt" < ${end}
      )
      SELECT COUNT(DISTINCT "userId") FILTER (WHERE day = ${day})::int AS dau,
             COUNT(DISTINCT "userId") FILTER (WHERE day > ${addDays(day, -7)})::int AS wau,
             COUNT(DISTINCT "userId")::int AS mau
      FROM seen`),
  ]);
  const bySource: Record<string, number> = {};
  for (const s of sources) bySource[s.source ?? "unknown"] = s._count._all;
  const a = act[0] ?? { dau: 0, wau: 0, mau: 0 };
  return { day, users, newUsers, dau: a.dau, wau: a.wau, mau: a.mau, visits, newVisits, friendships, bySource };
}

/** Writes today and yesterday, and fills any missing day back to the first account. */
export async function snapshotGrowth(now = new Date()): Promise<number> {
  const today = sgDay(now);
  const first = await prisma.user.findFirst({ orderBy: { createdAt: "asc" }, select: { createdAt: true } });
  if (!first) return 0;
  const have = new Set((await prisma.growthDay.findMany({ select: { day: true } })).map((d) => d.day));
  const todo: string[] = [];
  for (let d = sgDay(first.createdAt); d <= today; d = addDays(d, 1)) {
    if (!have.has(d) || d === today || d === addDays(today, -1)) todo.push(d);
  }
  for (const d of todo) {
    const data = await numbersFor(d);
    await prisma.growthDay.upsert({ where: { day: d }, create: { day: d, data }, update: { data } });
  }
  return todo.length;
}

export function startGrowthSnapshots() {
  const run = async () => {
    await snapshotGrowth().catch((e) => console.warn("Growth snapshot failed:", (e as Error).message));
    // Crash reports are kept 60 days (privacy policy: "a few weeks").
    await prisma.appDiagnostic.deleteMany({ where: { createdAt: { lt: new Date(Date.now() - 60 * DAY) } } }).catch(() => {});
  };
  setTimeout(run, 60_000).unref();
  setInterval(run, 3_600_000).unref();
}

export type Cohort = { week: string; size: number; d1: number | null; d7: number | null; d30: number | null };

/** Weekly sign-up cohorts (Monday, Singapore time), and the share still active 1, 7 and 30 days after joining. */
export async function cohorts(weeks = 12): Promise<Cohort[]> {
  const rows = await prisma.$queryRaw<{ week: string; size: number; d1: number; d7: number; d30: number; age: number }[]>(Prisma.sql`
    WITH u AS (
      SELECT id, "createdAt",
             date_trunc('week', "createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${TZ}) AS wk
      FROM "User" WHERE "createdAt" >= now() - make_interval(weeks => ${weeks + 1}::int)
    ),
    seen AS (
      SELECT "userId", (day::date) AS d FROM "ActiveDay"
      UNION
      SELECT "userId", ("createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${TZ})::date FROM "VisitEntry"
    ),
    back AS (
      SELECT u.id, u.wk,
             bool_or(s.d >= (u."createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${TZ})::date + 1) AS b1,
             bool_or(s.d >= (u."createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${TZ})::date + 7) AS b7,
             bool_or(s.d >= (u."createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${TZ})::date + 30) AS b30
      FROM u LEFT JOIN seen s ON s."userId" = u.id GROUP BY u.id, u.wk
    )
    SELECT to_char(wk, 'YYYY-MM-DD') AS week, COUNT(*)::int AS size,
           COUNT(*) FILTER (WHERE b1)::int AS d1, COUNT(*) FILTER (WHERE b7)::int AS d7, COUNT(*) FILTER (WHERE b30)::int AS d30,
           EXTRACT(DAY FROM (now() AT TIME ZONE ${TZ}) - wk)::int AS age
    FROM back GROUP BY wk ORDER BY wk`);
  // A rate only counts once the whole cohort has had the time (joined at most 6 days into the week).
  const rate = (n: number, size: number, need: number, age: number) => (age >= need + 6 && size > 0 ? Math.round((n / size) * 1000) / 1000 : null);
  return rows.map((r) => ({ week: r.week, size: r.size, d1: rate(r.d1, r.size, 1, r.age), d7: rate(r.d7, r.size, 7, r.age), d30: rate(r.d30, r.size, 30, r.age) }));
}
