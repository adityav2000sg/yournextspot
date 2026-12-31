import { keep, keptList, letGo, putBack } from "../lib/kept.js";
import { weight } from "../lib/reportReasons.js";
import { Router, type Request } from "express";
import { Prisma } from "@prisma/client";
import { removeMessage, stirCrewChats } from "../lib/chats.js";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { forgetStanding, requireAuth, type AuthPayload } from "../lib/auth.js";
import { forgetGoneReporters, tellThem } from "../lib/moderation.js";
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

// ---------- N22 Reports: hide, dismiss, ban (editors only) ----------

/** Open reports, newest first, grouped so one comment reported by three people is one row. */
adminRouter.get("/admin/reports", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  const open = await prisma.contentReport.findMany({
    where: { status: "open", OR: [{ commentId: { not: null } }, { visitId: { not: null } }, { reportedUserId: { not: null } }, { crewId: { not: null } }] },
    orderBy: { createdAt: "desc" },
    take: 300,
    include: {
      reportedUser: { select: { id: true, displayName: true, bannedAt: true } },
      reporter: { select: { displayName: true, username: true } },
    },
  });
  // Who said so: for the editors only, never for the person reported. It goes in `details`, which every version shows.
  const by = (u: { displayName: string | null; username: string | null } | null) => (u ? [u.displayName ?? "Someone without a name", u.username ? `(@${u.username})` : ""].filter(Boolean).join(" ") : "someone who has left Chili");
  const said = new Map<string, string[]>();
  const rows = new Map<string, { id: string; kind: string; reason: string; details: string | null; commentText: string | null; visitId: string | null; reportedUser: { id: string; name: string; banned: boolean } | null; reporters: number; createdAt: Date }>();
  for (const r of open) {
    const kind = r.crewId ? "crew" : r.messageId ? "message" : r.commentId ? "comment" : r.visitId ? "visit" : "user";
    const key = r.crewId ? `g:${r.crewId}` : r.messageId ? `m:${r.messageId}` : r.commentId ? `c:${r.commentId}` : r.visitId ? `v:${r.visitId}` : `u:${r.reportedUserId}`;
    said.set(key, [...(said.get(key) ?? []), by(r.reporter)]);
    const cur = rows.get(key);
    if (cur) { cur.reporters++; if (weight(r.reason) > weight(cur.reason)) cur.reason = r.reason; continue; }
    rows.set(key, {
      id: r.id, kind, reason: r.reason, details: r.details, commentText: r.commentText, visitId: r.visitId,
      reportedUser: r.reportedUser ? { id: r.reportedUser.id, name: r.reportedUser.displayName ?? "Someone", banned: !!r.reportedUser.bannedAt } : null,
      reporters: 1, createdAt: r.createdAt,
    });
  }
  for (const [key, row] of rows) row.details = [row.details, `Reported by ${[...new Set(said.get(key))].slice(0, 5).join(", ")}`].filter(Boolean).join(" · ");
  // A child in danger first, then anything somebody called illegal.
  res.set("Cache-Control", "private, no-store").json({ reports: [...rows.values()].sort((a, b) => weight(b.reason) - weight(a.reason)) });
});

/** Every open report about the same thing as this one. */
async function sameTarget(id: string) {
  const r = await prisma.contentReport.findUnique({ where: { id } });
  if (!r) return null;
  const where = r.crewId ? { crewId: r.crewId } : r.messageId ? { messageId: r.messageId } : r.commentId ? { commentId: r.commentId } : r.visitId ? { visitId: r.visitId, commentId: null } : { reportedUserId: r.reportedUserId, visitId: null, commentId: null, messageId: null };
  return { r, where: { ...where, status: "open" } };
}

/**
 * Hide: a comment or chat message is deleted (its words stay on the report); a reported visit is deleted, and so is a crew. Whoever wrote
 * it gets a notice in the app saying what went, why, and how to ask for another look. {tell: false} leaves that out, for when
 * telling them could get in the way of the police or put somebody at risk.
 */
adminRouter.post("/admin/reports/:id/hide", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const t = await sameTarget(req.params.id);
  if (!t) return res.status(404).json({ error: "That report isn't there any more." });
  // Kept for 30 days, so it can be put back if they object and are right.
  await keep(t.r, false);
  const visit = !t.r.messageId && !t.r.commentId && t.r.visitId
    ? await prisma.visitEntry.findUnique({ where: { id: t.r.visitId }, select: { userId: true, customName: true } }) : null;
  // A crew goes whole, with its chat and its links. Everyone who was in it hears that it did.
  const crew = t.r.crewId ? await prisma.crew.findUnique({ where: { id: t.r.crewId }, select: { id: true, name: true, members: { select: { userId: true } } } }) : null;
  if (crew) await prisma.crew.deleteMany({ where: { id: crew.id } });
  else if (t.r.messageId) await removeMessage(t.r.messageId);
  else if (t.r.commentId) await prisma.visitComment.deleteMany({ where: { id: t.r.commentId } });
  else if (t.r.visitId) await prisma.visitEntry.deleteMany({ where: { id: t.r.visitId } });
  const done = await prisma.contentReport.updateMany({ where: t.where, data: { status: "actioned" } });
  // Deleting the visit sets visitId to null on its reports, so mark this one directly too.
  await prisma.contentReport.update({ where: { id: t.r.id }, data: { status: "actioned" } }).catch(() => null);
  await forgetGoneReporters();
  if (t.r.crewId) {
    const heard = crew && req.body?.tell !== false ? await Promise.all(crew.members.map((m) => tellThem(m.userId, { kind: "crew", name: crew.name }))) : [];
    return res.json({ ok: true, reports: done.count, told: heard.some(Boolean) });
  }
  const kind = t.r.messageId ? "message" as const : t.r.commentId ? "comment" as const : t.r.visitId ? "visit" as const : null;
  const told = !!kind && req.body?.tell !== false
    && await tellThem(visit?.userId ?? t.r.reportedUserId, { kind, name: kind === "visit" ? visit?.customName?.trim() || "a spot" : t.r.commentText ?? "" });
  res.json({ ok: true, reports: done.count, told });
});

/**
 * Keep for the police: a visit or comment is hidden from everyone else, a copy is held for a year even if the account is deleted, and its owner isn't
 * told and sees nothing change. Nothing here sends it anywhere.
 */
adminRouter.post("/admin/reports/:id/keep", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const t = await sameTarget(req.params.id);
  if (!t) return res.status(404).json({ error: "That report isn't there any more." });
  const kept = await keep(t.r, true);
  if (!kept) return res.status(409).json({ error: "There's nothing left to keep: it has been deleted. The report stays, with the words on it." });
  // Held, a visit or comment is hidden from everyone else. A chat message, a crew and a person aren't: their report stays open,
  // so an editor deletes it or bans them next. The copy stays either way.
  const hides = !t.r.crewId && !t.r.messageId && !!(t.r.visitId || t.r.commentId);
  const done = hides ? await prisma.contentReport.updateMany({ where: t.where, data: { status: "held" } }) : { count: 0 };
  res.json({ ok: true, reports: done.count, photos: kept.photos, missed: kept.missed, stillUp: !hides });
});

/** What's being kept, newest first: whose it is, and the start of the words. Photos are only counted, never shown. */
adminRouter.get("/admin/kept", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  res.set("Cache-Control", "private, no-store").json({ kept: await keptList() });
});

/** They objected, and were right: back as it was, and they're told. */
adminRouter.post("/admin/kept/:id/restore", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const r = await putBack(req.params.id);
  if (r === "gone") return res.status(409).json({ error: "It can't go back: what it was on, or the account, isn't there any more." });
  if (r === "none") return res.status(404).json({ error: "That isn't being kept any more." });
  res.json({ ok: true });
});

/** The police are done with it. The copy goes, and the report opens again so an editor can delete or dismiss it. */
adminRouter.post("/admin/kept/:id/release", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  if (!(await letGo(req.params.id))) return res.status(404).json({ error: "That isn't being kept any more." });
  res.json({ ok: true });
});

adminRouter.post("/admin/reports/:id/dismiss", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const t = await sameTarget(req.params.id);
  if (!t) return res.status(404).json({ error: "That report isn't there any more." });
  const done = await prisma.contentReport.updateMany({ where: t.where, data: { status: "dismissed" } });
  await forgetGoneReporters();
  res.json({ ok: true, reports: done.count });
});

/**
 * Ban: out of sight of everyone, seeing nobody, and unable to write to or share with anyone (lib/moderation.ts). Their
 * own diary, their export and Delete account go on working. Unban with DELETE and everything is as it was. Their open
 * reports are closed. They're told why and how to object, unless {tell: false}.
 */
adminRouter.post("/admin/users/:id/ban", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const u = await prisma.user.findUnique({ where: { id: req.params.id }, select: { id: true, email: true } });
  if (!u) return res.status(404).json({ error: "That person isn't on Chili any more." });
  if (env.adminEmails.includes(u.email.toLowerCase())) return res.status(400).json({ error: "Editors can't be banned." });
  await prisma.user.update({ where: { id: u.id }, data: { bannedAt: new Date() } });
  await prisma.contentReport.updateMany({ where: { reportedUserId: u.id, status: "open" }, data: { status: "actioned" } });
  await forgetGoneReporters();
  forgetStanding(u.id);
  await stirCrewChats([u.id]);
  const told = req.body?.tell !== false && await tellThem(u.id, { kind: "ban" });
  res.json({ ok: true, banned: true, told });
});

adminRouter.delete("/admin/users/:id/ban", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  await prisma.user.updateMany({ where: { id: req.params.id }, data: { bannedAt: null } });
  forgetStanding(req.params.id);
  await stirCrewChats([req.params.id]);
  res.json({ ok: true, banned: false });
});
