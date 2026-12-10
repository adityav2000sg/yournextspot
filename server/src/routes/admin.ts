import { Router, type Request } from "express";
import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { safeTimeZone } from "../lib/friendStats.js";

/**
 * Growth numbers for Chili's editors (ADMIN_EMAILS) only: sign-ups, people logging, retention, top cities.
 * "Active" means they logged something (a visit was saved to the server) in that window; opening the app isn't recorded.
 * Counts only, never anyone's name, email or places.
 */
export const adminRouter = Router();

const DAY = 24 * 3_600_000;
const isAdmin = (req: Request) =>
  env.adminEmails.includes(((req as Request & { auth?: AuthPayload }).auth?.email ?? "").toLowerCase());

type WeekRow = { weekStart: string; newUsers: number; activeUsers: number; visits: number };

adminRouter.get("/admin/stats", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  // Weeks start on Monday in this zone (the app sends its own; Singapore otherwise).
  const tz = safeTimeZone(typeof req.query.tz === "string" ? req.query.tz : "Asia/Singapore");
  const now = Date.now();
  const since7 = new Date(now - 7 * DAY);
  const since30 = new Date(now - 30 * DAY);

  const [users, newUsers7d, visits, visits7d, friendships, publicLists, active7d, active30d, weeks, cities, retention, findable] = await Promise.all([
    prisma.user.count(),
    prisma.user.count({ where: { createdAt: { gte: since7 } } }),
    prisma.visitEntry.count(),
    prisma.visitEntry.count({ where: { createdAt: { gte: since7 } } }),
    prisma.friendship.count({ where: { status: "accepted" } }),
    prisma.user.count({ where: { publicList: true } }),
    prisma.$queryRaw<{ n: number }[]>`SELECT COUNT(DISTINCT "userId")::int AS n FROM "VisitEntry" WHERE "createdAt" >= ${since7}`,
    prisma.$queryRaw<{ n: number }[]>`SELECT COUNT(DISTINCT "userId")::int AS n FROM "VisitEntry" WHERE "createdAt" >= ${since30}`,
    // Eight weeks, oldest first, with zeros for quiet weeks. Timestamps are stored as UTC.
    prisma.$queryRaw<WeekRow[]>`
      WITH weeks AS (
        SELECT generate_series(date_trunc('week', now() AT TIME ZONE ${tz}) - interval '7 weeks',
                               date_trunc('week', now() AT TIME ZONE ${tz}), interval '1 week') AS wk
      ),
      v AS (
        SELECT date_trunc('week', "createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${tz}) AS wk,
               COUNT(*)::int AS visits, COUNT(DISTINCT "userId")::int AS active
        FROM "VisitEntry" WHERE "createdAt" >= (now() AT TIME ZONE 'UTC') - interval '9 weeks' GROUP BY 1
      ),
      u AS (
        SELECT date_trunc('week', "createdAt" AT TIME ZONE 'UTC' AT TIME ZONE ${tz}) AS wk, COUNT(*)::int AS n
        FROM "User" WHERE "createdAt" >= (now() AT TIME ZONE 'UTC') - interval '9 weeks' GROUP BY 1
      )
      SELECT to_char(weeks.wk, 'YYYY-MM-DD') AS "weekStart", COALESCE(u.n, 0) AS "newUsers",
             COALESCE(v.active, 0) AS "activeUsers", COALESCE(v.visits, 0) AS visits
      FROM weeks LEFT JOIN u ON u.wk = weeks.wk LEFT JOIN v ON v.wk = weeks.wk
      ORDER BY weeks.wk`,
    prisma.visitEntry.groupBy({
      by: ["city"],
      where: { city: { not: null } },
      _count: { city: true },
      orderBy: { _count: { city: "desc" } },
      take: 8,
    }),
    // Still logging after a week: of everyone who signed up 7 to 90 days ago, the share who saved a visit on day 7 or later.
    prisma.$queryRaw<{ cohort: number; kept: number }[]>(Prisma.sql`
      SELECT COUNT(*)::int AS cohort,
             COUNT(*) FILTER (WHERE EXISTS (
               SELECT 1 FROM "VisitEntry" v WHERE v."userId" = u.id AND v."createdAt" >= u."createdAt" + interval '7 days'
             ))::int AS kept
      FROM "User" u
      WHERE u."createdAt" <= ${new Date(now - 7 * DAY)} AND u."createdAt" >= ${new Date(now - 90 * DAY)}`),
    // Who friends can find from their contacts: by a confirmed phone number, by a real (not hidden) email, or not at all.
    prisma.$queryRaw<{ phone: number; email: number; neither: number }[]>`
      SELECT COUNT(*) FILTER (WHERE "phoneHash" IS NOT NULL)::int AS phone,
             COUNT(*) FILTER (WHERE "emailHash" IS NOT NULL)::int AS email,
             COUNT(*) FILTER (WHERE "phoneHash" IS NULL AND "emailHash" IS NULL)::int AS neither
      FROM "User"`,
  ]);

  const r = retention[0];
  res.set("Cache-Control", "private, no-store").json({
    generatedAt: new Date(now).toISOString(),
    timeZone: tz,
    users,
    newUsers7d,
    active7d: active7d[0]?.n ?? 0,
    active30d: active30d[0]?.n ?? 0,
    visits,
    visits7d,
    friendships,
    publicLists,
    d7Retention: r && r.cohort > 0 ? Math.round((r.kept / r.cohort) * 1000) / 1000 : null,
    d7Cohort: r?.cohort ?? 0,
    weeks,
    topCities: cities.map((c) => ({ city: c.city as string, visits: c._count.city })),
    findable: { byPhone: findable[0]?.phone ?? 0, byEmail: findable[0]?.email ?? 0, neither: findable[0]?.neither ?? 0 },
  });
});
