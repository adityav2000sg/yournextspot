import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { DEMO_EMAIL } from "./demoFriend.js";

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

/** Chili's own editors and the demo friend aren't users: counted in, a handful of people looks like a habit. */
export const notOurs = () => Prisma.sql`COALESCE(lower(u.email), '') <> ALL (${[...env.adminEmails, DEMO_EMAIL]}::text[])`;
const localDay = (column: Prisma.Sql) => Prisma.sql`(${column} AT TIME ZONE 'UTC' AT TIME ZONE ${TZ})::date`;

export type Cohort = { week: string; size: number; d1: number | null; d7: number | null; d30: number | null };

/**
 * Weekly sign-up cohorts (Monday, Singapore time), and the share that came back: the day after joining (d1), in the
 * week from day 7 (d7) and in the week from day 30 (d30). Each counts its own days only, so someone back on day 40
 * isn't also counted at day 7.
 */
export async function cohorts(weeks = 12): Promise<Cohort[]> {
  const rows = await prisma.$queryRaw<{ week: string; size: number; d1: number; d7: number; d30: number; age: number }[]>(Prisma.sql`
    WITH people AS (
      SELECT u.id, ${localDay(Prisma.sql`u."createdAt"`)} AS joined
      FROM "User" u WHERE u."createdAt" >= now() - make_interval(weeks => ${weeks + 1}::int) AND ${notOurs()}
    ),
    seen AS (
      SELECT "userId", (day::date) AS d FROM "ActiveDay"
      UNION
      SELECT "userId", ${localDay(Prisma.sql`"createdAt"`)} FROM "VisitEntry"
    ),
    back AS (
      SELECT p.id, date_trunc('week', p.joined) AS wk,
             bool_or(s.d - p.joined = 1) AS b1,
             bool_or(s.d - p.joined BETWEEN 7 AND 13) AS b7,
             bool_or(s.d - p.joined BETWEEN 30 AND 36) AS b30
      FROM people p LEFT JOIN seen s ON s."userId" = p.id GROUP BY p.id, p.joined
    )
    SELECT to_char(wk, 'YYYY-MM-DD') AS week, COUNT(*)::int AS size,
           COUNT(*) FILTER (WHERE b1)::int AS d1, COUNT(*) FILTER (WHERE b7)::int AS d7, COUNT(*) FILTER (WHERE b30)::int AS d30,
           ((now() AT TIME ZONE ${TZ})::date - wk::date)::int AS age
    FROM back GROUP BY wk ORDER BY wk`);
  // A rate only counts once the last to join that week (its Sunday) has had every one of those days.
  const rate = (n: number, size: number, lastDay: number, age: number) => (age > lastDay + 6 && size > 0 ? Math.round((n / size) * 1000) / 1000 : null);
  return rows.map((r) => ({ week: r.week, size: r.size, d1: rate(r.d1, r.size, 1, r.age), d7: rate(r.d7, r.size, 13, r.age), d30: rate(r.d30, r.size, 36, r.age) }));
}

/** People who log, not just open: in the last 7 days, ever, and on a second day. `people` is everyone who joined by then. */
export type Loggers = { week: number; ever: number; again: number; people: number };

export async function loggers(joinedBy = new Date()): Promise<Loggers> {
  const [row] = await prisma.$queryRaw<Loggers[]>(Prisma.sql`
    WITH people AS (SELECT u.id FROM "User" u WHERE u."createdAt" <= ${joinedBy} AND ${notOurs()}),
    logged AS (
      SELECT v."userId", COUNT(DISTINCT ${localDay(Prisma.sql`v."createdAt"`)}) AS days, MAX(v."createdAt") AS last
      FROM "VisitEntry" v JOIN people p ON p.id = v."userId" WHERE v.verdict IS NOT NULL GROUP BY v."userId"
    )
    SELECT COUNT(*) FILTER (WHERE last >= (now() AT TIME ZONE 'UTC') - interval '7 days')::int AS week, COUNT(*)::int AS ever,
           COUNT(*) FILTER (WHERE days > 1)::int AS again, (SELECT COUNT(*) FROM people)::int AS people
    FROM logged`);
  return row;
}

/**
 * The first two weeks of whoever joined in the last `days` days, without us: can Chili reach them (a phone of theirs
 * takes alerts), do they have a friend on Chili, and have they logged a place. Counts only.
 */
export type FirstWeeks = { people: number; alerts: number; friend: number; logged: number };

export async function firstWeeks(days = 14, now = new Date()): Promise<FirstWeeks> {
  const since = new Date(now.getTime() - days * 86_400_000);
  const [row] = await prisma.$queryRaw<FirstWeeks[]>(Prisma.sql`
    SELECT COUNT(*)::int AS people,
           COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM "PushToken" t WHERE t."userId" = u.id))::int AS alerts,
           COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM "Friendship" f WHERE f.status = 'accepted' AND (f."requesterId" = u.id OR f."addresseeId" = u.id)))::int AS friend,
           COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM "VisitEntry" v WHERE v."userId" = u.id AND v.verdict IS NOT NULL))::int AS logged
    FROM "User" u WHERE u."createdAt" > ${since} AND u."createdAt" <= ${now} AND ${notOurs()}`);
  return row;
}

/** One plain line for the daily email. Nothing when nobody joined. */
export function firstWeeksLine(f: FirstWeeks | undefined, days = 14): string {
  if (!f || f.people === 0) return "";
  return `New in the last ${days} days (without us): ${f.people}. Alerts on: ${f.alerts}. Has a friend: ${f.friend}. Logged a place: ${f.logged}.`;
}

/**
 * Do people keep opening Chili, week by week (Monday, Singapore time)? For everyone without Pro: how many opened it
 * that week, and how many of them the week after, split by how often they opened it (`often` is on 3 days or more,
 * so they met the ask on opening the most). `asks` is how many times that ask was shown. Finished weeks only.
 */
export type ComeBack = { week: string; asks: number; few: { people: number; back: number }; often: { people: number; back: number } };

export async function comeBack(weeks = 10): Promise<ComeBack[]> {
  const rows = await prisma.$queryRaw<{ week: string; asks: number; few: number; fewBack: number; often: number; oftenBack: number }[]>(Prisma.sql`
    WITH this AS (SELECT date_trunc('week', now() AT TIME ZONE ${TZ})::date AS monday),
    weekly AS (
      SELECT a."userId" AS id, date_trunc('week', a.day::date)::date AS wk, COUNT(*) AS days
      FROM "ActiveDay" a JOIN "User" u ON u.id = a."userId", this
      WHERE a.day::date >= this.monday - ${(weeks + 1) * 7}::int AND ${notOurs()} AND (u."proUntil" IS NULL OR u."proUntil" < (now() AT TIME ZONE 'UTC'))
      GROUP BY 1, 2
    ),
    asked AS (
      SELECT date_trunc('week', day::date)::date AS wk, SUM(count)::int AS asks
      FROM "SetupStepDay" WHERE flow = 'pro-open' AND step = 'seen' GROUP BY 1
    )
    SELECT to_char(w.wk, 'YYYY-MM-DD') AS week, COALESCE(MAX(asked.asks), 0)::int AS asks,
           COUNT(*) FILTER (WHERE w.days < 3)::int AS few, COUNT(n.id) FILTER (WHERE w.days < 3)::int AS "fewBack",
           COUNT(*) FILTER (WHERE w.days >= 3)::int AS often, COUNT(n.id) FILTER (WHERE w.days >= 3)::int AS "oftenBack"
    FROM weekly w CROSS JOIN this LEFT JOIN weekly n ON n.id = w.id AND n.wk = w.wk + 7 LEFT JOIN asked ON asked.wk = w.wk
    WHERE w.wk + 14 <= this.monday
    GROUP BY w.wk ORDER BY w.wk`);
  return rows.map((r) => ({ week: r.week, asks: r.asks, few: { people: r.few, back: r.fewBack }, often: { people: r.often, back: r.oftenBack } }));
}
