import { Router, type Request } from "express";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { liveAuth, requireAuth, type AuthPayload } from "../lib/auth.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { PERSON_SOURCES, SOURCES, cohorts, kFactor, comeBack, loggers, sgDay, addDays, snapshotGrowth } from "../lib/growth.js";
import { findByCode, normaliseCode, requestOrAccept } from "./native.js";
import { claimLink } from "./outings.js";
import { blockedIds } from "../lib/social.js";
import { DEMO_FRIEND_CODE } from "../lib/demoFriend.js";
import { SETUP_FLOWS, SETUP_STEPS, countSetupStep, setupFunnel } from "../lib/setupSteps.js";
import { proNumbers } from "../lib/pro.js";
import { proLeaving } from "../lib/proLeaving.js";
import { PRO_DID, PRO_FROM, countPro, proFunnel } from "../lib/proSeen.js";
import { eatNumbers } from "../lib/eat.js";
import { SHARE_DID, SHARE_WHAT, countShare, shareWeeks } from "../lib/shares.js";
import { NUDGE_DID, NUDGE_KINDS, countNudge, nudgeNumbers } from "../lib/nudges.js";
import { backupDays, backupNow } from "../lib/backup.js";
import { drillAndRecord, lastDrill } from "../lib/restoreDrill.js";

/**
 * Growth and health plumbing, mounted under /native:
 * - POST /diagnostics: crash, hang and slow-launch reports from MetricKit on people's phones.
 * - POST /me/source: where a new person came from, sent once by the app.
 * - POST /setup-step: one more phone reached this screen of the first open (a count, never who).
 * - POST /pro/seen: the Pro screen was opened, or won someone over, and from where (a count, never who).
 * - POST /shared: a card was sent or saved (a count, never who, which place or where it went).
 * - GET /admin/growth: the founder-story numbers for Chili's editors (ADMIN_EMAILS).
 */
export const growthRouter = Router();

const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const isAdmin = (req: Request) => env.adminEmails.includes((me(req)?.email ?? "").toLowerCase());
const diagTries = slidingWindow(50, 24 * 3_600_000, "growth.diagTries");

// Counted in memory only, so no address is stored.
const setupTries = slidingWindow(60, 3_600_000);
const proTries = slidingWindow(60, 3_600_000);
const shareTries = slidingWindow(60, 3_600_000);
const nudgeTries = slidingWindow(60, 3_600_000);

const Diagnostic = z.object({
  kind: z.enum(["crash", "hang", "launch", "disk", "cpu"]),
  appVersion: z.string().trim().min(1).max(20),
  build: z.string().trim().min(1).max(20),
  os: z.string().trim().min(1).max(40),
  device: z.string().trim().min(1).max(40),
  signature: z.string().trim().min(1).max(300),
  payload: z.unknown(),
});

/** Sent by the app when MetricKit hands it yesterday's reports. Signed in or not (a crash can come before sign-in). */
growthRouter.post("/diagnostics", async (req, res) => {
  const who = (await liveAuth(req))?.userId ?? null;
  if (!diagTries.take(who ?? `ip:${req.ip}`)) return res.status(429).json(TOO_MANY);
  const body = Diagnostic.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Couldn't read that report." });
  // MetricKit payloads can be large; keep the first 32 KB, which holds the stack we need.
  let payload: unknown = body.data.payload ?? null;
  const text = JSON.stringify(payload);
  if (text && text.length > 32_000) payload = { truncated: true, head: text.slice(0, 32_000) };
  await prisma.appDiagnostic.create({
    data: { ...body.data, payload: payload as object, userId: who },
  });
  res.status(204).end();
});

growthRouter.post("/setup-step", async (req, res) => {
  if (!setupTries.take(`ip:${req.ip}`)) return res.status(429).json(TOO_MANY);
  const body = z.object({ flow: z.enum(SETUP_FLOWS), step: z.enum(SETUP_STEPS) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Unknown step." });
  await countSetupStep(body.data.flow, body.data.step);
  res.status(204).end();
});

growthRouter.post("/pro/seen", requireAuth, async (req, res) => {
  if (!proTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
  const body = z.object({ from: z.enum(PRO_FROM).catch("other"), did: z.enum(PRO_DID), first: z.boolean().default(false) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Unknown Pro event." });
  await countPro(body.data.from, body.data.did, body.data.first);
  res.status(204).end();
});

growthRouter.post("/shared", requireAuth, async (req, res) => {
  if (!shareTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
  const body = z.object({
    what: z.enum(SHARE_WHAT).catch("other"), did: z.enum(SHARE_DID), first: z.boolean().default(false), alert: z.boolean().default(false),
  }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Unknown share." });
  // Our own shares would flatter the number.
  if (!isAdmin(req)) await countShare(body.data.what, body.data.did, body.data.first, body.data.alert);
  res.status(204).end();
});

/** A notification the app sent by itself, and what came of it (lib/nudges.ts). */
growthRouter.post("/nudges", requireAuth, async (req, res) => {
  if (!nudgeTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
  const body = z.object({ kind: z.enum(NUDGE_KINDS).catch("other"), did: z.enum(NUDGE_DID) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Unknown notification." });
  if (!isAdmin(req)) await countNudge(body.data.kind, body.data.did);
  res.status(204).end();
});

/**
 * Where this person came from: the link that first opened the app. Set once, in the first 7 days. `ref` is the
 * invite code, guest-link token, list, guide or Hot Takes token; we keep only the person it points to.
 */
growthRouter.post("/me/source", requireAuth, async (req, res) => {
  const body = z.object({ source: z.enum(SOURCES), ref: z.string().trim().max(120).optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Unknown source." });
  const userId = me(req).userId;
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { source: true, createdAt: true } });
  if (!user || user.source || Date.now() - user.createdAt.getTime() > 7 * 86_400_000) return res.status(204).end();
  const ref = await refOwner(body.data.source, body.data.ref);
  await prisma.user.update({ where: { id: userId }, data: { source: body.data.source, sourceRef: ref && ref !== userId ? ref : null } });
  // Taken once: the link they came in on does its part now, whatever they do with the rest of setup.
  if (ref && ref !== userId && body.data.ref) await cameInOn(userId, body.data.source, body.data.ref, ref).catch((e) => console.warn("Coming in on a link failed:", e));
  res.status(204).end();
});

/**
 * Somebody new, signed in a moment ago, who came by a friend's link. Version 1.3.5 says "You'll be friends the moment
 * you're signed in", and then waits for the end of setup and one more card, which is easy to close: the friend saw nothing
 * for minutes, or ever. A visit's own link is a one-use key, so it does here what opening it does. An invite's code is no
 * key (anyone can type it), so it asks: the friend can say yes at once, and the card still makes them friends by itself.
 */
async function cameInOn(userId: string, source: string, ref: string, owner: string): Promise<void> {
  const me = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
  if (!me?.displayName?.trim()) return;   // nobody could tell who's asking
  if (source === "guest") { await claimLink(userId, ref); return; }
  if (source !== "invite" || (await blockedIds(userId)).has(owner)) return;
  if (await prisma.user.count({ where: { id: owner, OR: [{ friendCode: DEMO_FRIEND_CODE }, { bannedAt: { not: null } }] } })) return;
  await requestOrAccept(userId, owner);
}

/** The person behind a link, or null. */
async function refOwner(source: string, ref: string | undefined): Promise<string | null> {
  if (!ref) return null;
  if (source === "invite") return (await findByCode(normaliseCode(ref)))?.id ?? null;
  if (source === "guest") return (await prisma.outingGuest.findUnique({ where: { token: ref }, select: { invitedById: true } }))?.invitedById ?? null;
  if (source === "list") return (await prisma.placeList.findFirst({ where: { shareToken: ref }, select: { userId: true } }))?.userId ?? null;
  if (source === "guide") return (await prisma.cityGuide.findUnique({ where: { token: ref }, select: { userId: true } }))?.userId ?? null;
  if (source === "hottakes") return (await prisma.hotTakesShare.findUnique({ where: { token: ref }, select: { userId: true } }))?.userId ?? null;
  return null;
}

growthRouter.get("/admin/growth", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  await snapshotGrowth().catch(() => 0);
  const since30 = new Date(Date.now() - 30 * 86_400_000);
  const since7 = new Date(Date.now() - 7 * 86_400_000);
  const [days, weekly, sources, broughtIn, mauRow, diags, pro, setup30d, proFunnel30d, log, weeksBack, shares, proLeaving30d, nudges28d, eat30d] = await Promise.all([
    prisma.growthDay.findMany({ orderBy: { day: "asc" } }),
    cohorts(12),
    prisma.user.groupBy({ by: ["source"], where: { createdAt: { gte: since30 } }, _count: { _all: true } }),
    prisma.user.count({ where: { createdAt: { gte: since30 }, source: { in: PERSON_SOURCES } } }),
    prisma.growthDay.findUnique({ where: { day: sgDay() } }),
    prisma.appDiagnostic.groupBy({
      by: ["signature", "kind"],
      where: { createdAt: { gte: since7 } },
      _count: { _all: true },
      _max: { createdAt: true, appVersion: true },
      orderBy: { _count: { signature: "desc" } },
      take: 20,
    }),
    proNumbers(),
    setupFunnel(30),
    proFunnel(30),
    loggers(),
    comeBack(10),
    shareWeeks(8),
    proLeaving(30),
    nudgeNumbers(28),
    eatNumbers(30),
  ]);
  const mau = (mauRow?.data as { mau?: number } | null)?.mau ?? 0;
  const sources30d: Record<string, number> = {};
  for (const s of sources) sources30d[s.source ?? "unknown"] = s._count._all;
  res.set("Cache-Control", "private, no-store").json({
    generatedAt: new Date().toISOString(),
    days: days.map((d) => d.data),
    cohorts: weekly,
    // People who log a visit, not just open the app (without Chili's editors and the demo friend).
    loggers: log,
    // Who came back the week after, by how often they open Chili: does the ask on opening put people off?
    comeBack: weeksBack,
    // How many people share a card each week, of everyone who opened Chili that week.
    shares,
    // The app's own notifications by kind: sent, opened, the place logged within two days, switched off.
    nudges28d,
    // "Where are we eating?": scans of the hoodie, links people sent on, and who went to the App Store.
    eat30d,
    kFactor30d: kFactor(broughtIn, mau),
    sources30d,
    // Chili Pro now: free trials, paying, and what they pay a month before Apple's share.
    pro,
    // The first open, screen by screen: how many reached each one.
    setup30d,
    // The Pro screen: who saw it, from where, and the share of people it won over.
    proFunnel30d,
    // Who leaves Pro, how soon, and who comes back.
    proLeaving30d,
    diagnostics: diags.map((d) => ({ signature: d.signature, kind: d.kind, count: d._count._all, lastSeen: d._max.createdAt, appVersion: d._max.appVersion })),
    firstDay: days[0]?.day ?? null,
    weekAgo: addDays(sgDay(), -7),
  });
});

/** S1: which nightly backups exist, and a way to take one now (editors only). */
growthRouter.get("/admin/backups", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  const [days, drill] = await Promise.all([backupDays().catch(() => []), lastDrill()]);
  res.set("Cache-Control", "private, no-store").json({ days, drill });
});
/** N23: restore the newest backup into a throwaway schema now, and report whether every row came back. */
growthRouter.post("/admin/backups/drill", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  res.json(await drillAndRecord());
});
growthRouter.post("/admin/backups", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  try {
    res.json(await backupNow());
  } catch (e) {
    res.status(503).json({ error: (e as Error).message });
  }
});
