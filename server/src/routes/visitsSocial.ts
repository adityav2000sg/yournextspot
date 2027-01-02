import { NOT_REPORTED } from "../lib/moderation.js";
import { Router, type Request } from "express";
import { z } from "zod";
import { closeness } from "../lib/follows.js";
import { mask, unmask } from "../lib/mask.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { pushToUser } from "../lib/push.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { firstOf, pushText, yourSpot } from "../lib/pushText.js";

/**
 * G10 chilis and comments on visits, and Q8 "closed for good". Mounted under /native.
 *
 * Who can see a visit's chilis and comments: its owner, and the owner's friends who can see the visit (sharing on,
 * nobody blocked either way). A reported comment is hidden until an editor has looked at it.
 */
export const visitsSocialRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

// People who aren't friends know a visit and its comments by an unreadable id (lib/mask.ts).
for (const p of ["visitId", "id"]) visitsSocialRouter.param(p, (req, _res, next, v: string) => { req.params[p] = unmask(v); next(); });

const commentTries = slidingWindow(100, 24 * 3_600_000, "social.commentTries");
const chiliTries = slidingWindow(300, 24 * 3_600_000, "social.chiliTries");
const closedTries = slidingWindow(20, 24 * 3_600_000, "social.closedTries");
// One push per person per visit per kind an hour, so a burst of chilis is one alert.
const pushOnce = slidingWindow(1, 3_600_000, "social.pushOnce");
export const CLOSED_AFTER = 2;

type Visit = { id: string; userId: string; customName: string | null };

/** The visit if `viewer` may see it, else null. */
export async function visibleVisit(viewer: string, visitId: string): Promise<Visit | null> {
  const v = await prisma.visitEntry.findUnique({
    where: { id: visitId },
    select: { id: true, userId: true, customName: true, verdict: true, justMe: true, user: { select: { shareVisits: true } } },
  });
  if (!v) return null;
  if (v.userId === viewer) return v;
  if (v.verdict === null || v.justMe || !v.user.shareVisits) return null;
  if (!(await prisma.visitEntry.count({ where: { id: v.id, ...NOT_REPORTED } }))) return null;
  // Friends, and for people who chose an account: followers, and anyone when it is public.
  return (await closeness(viewer, v.userId)) === "none" ? null : v;
}

const firstName = (n: string | null | undefined) => (n ?? "").trim().split(/\s+/)[0] || "A friend";
const placeName = (v: Visit) => v.customName?.trim() || "your spot";

/** Counts for a set of visits, for the feed and the visit view. */
export async function socialCounts(viewer: string, visitIds: string[]) {
  if (visitIds.length === 0) return new Map<string, { chilis: number; chilied: boolean; comments: number }>();
  const [chilis, mine, comments, hidden] = await Promise.all([
    prisma.visitChili.groupBy({ by: ["visitId"], where: { visitId: { in: visitIds } }, _count: { _all: true } }),
    prisma.visitChili.findMany({ where: { visitId: { in: visitIds }, userId: viewer }, select: { visitId: true } }),
    prisma.visitComment.groupBy({ by: ["visitId"], where: { visitId: { in: visitIds } }, _count: { _all: true } }),
    hiddenComments(visitIds),
  ]);
  const hiddenBy = new Map<string, number>();
  for (const h of hidden) hiddenBy.set(h.visitId, (hiddenBy.get(h.visitId) ?? 0) + 1);
  const out = new Map<string, { chilis: number; chilied: boolean; comments: number }>();
  const mineSet = new Set(mine.map((m) => m.visitId));
  for (const id of visitIds) out.set(id, { chilis: 0, chilied: mineSet.has(id), comments: 0 });
  for (const c of chilis) out.get(c.visitId)!.chilis = c._count._all;
  for (const c of comments) out.get(c.visitId)!.comments = Math.max(0, c._count._all - (hiddenBy.get(c.visitId) ?? 0));
  return out;
}

const BANNED = { error: "Your account can't comment or give chilis right now. Write to Chili support if you think this is a mistake." };
async function isBanned(userId: string) {
  return !!(await prisma.user.findUnique({ where: { id: userId }, select: { bannedAt: true } }))?.bannedAt;
}

/** Comments somebody reported that no editor has looked at yet. Like a post (NOT_REPORTED), one that was cleared stays up. */
async function hiddenComments(visitIds: string[]) {
  const reported = await prisma.contentReport.findMany({
    where: { commentId: { not: null }, visitId: { in: visitIds }, status: { in: ["open", "held", "dismissed"] } }, select: { commentId: true, status: true },
  });
  const held = new Set(reported.filter((r) => r.status === "held").map((r) => r.commentId));
  const cleared = new Set(reported.filter((r) => r.status === "dismissed" && !held.has(r.commentId)).map((r) => r.commentId));
  const ids = reported.filter((r) => !cleared.has(r.commentId)).map((r) => r.commentId!);
  if (ids.length === 0) return [];
  return prisma.visitComment.findMany({ where: { id: { in: ids } }, select: { id: true, visitId: true } });
}

visitsSocialRouter.post("/visits/:visitId/chili", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!chiliTries.take(userId)) return res.status(429).json(TOO_MANY);
  if (await isBanned(userId)) return res.status(403).json(BANNED);
  const v = await visibleVisit(userId, req.params.visitId);
  if (!v) return res.status(404).json({ error: "That visit isn't there any more." });
  const made = await prisma.visitChili.createMany({ data: [{ visitId: v.id, userId }], skipDuplicates: true });
  if (made.count && v.userId !== userId && pushOnce.take(`chili:${v.id}`)) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    void pushToUser(v.userId, (l) => pushText.chili(firstOf(from?.displayName, l), v.customName?.trim() || yourSpot[l], l),
      { thread: "visit-social", kind: "chili", collapseId: `chili-${v.id}`, data: { visitId: v.id }, from: userId });
  }
  const chilis = await prisma.visitChili.count({ where: { visitId: v.id } });
  res.json({ chilis, chilied: true });
});

visitsSocialRouter.delete("/visits/:visitId/chili", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.visitChili.deleteMany({ where: { visitId: req.params.visitId, userId } });
  const chilis = await prisma.visitChili.count({ where: { visitId: req.params.visitId } });
  res.json({ chilis, chilied: false });
});

/** Who gave it a chili (names for the visit view). */
visitsSocialRouter.get("/visits/:visitId/chilis", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const v = await visibleVisit(userId, req.params.visitId);
  if (!v) return res.status(404).json({ error: "That visit isn't there any more." });
  const blocked = await blockedIds(userId);
  const rows = await prisma.visitChili.findMany({
    where: { visitId: v.id }, orderBy: { createdAt: "desc" }, take: 100,
    include: { user: { select: { id: true, displayName: true, avatarAt: true } } },
  });
  res.json({ people: rows.filter((r) => !blocked.has(r.userId)).map((r) => person(r.user)) });
});

const person = (u: { id: string; displayName: string | null; avatarAt?: Date | null }) =>
  ({ id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null });

visitsSocialRouter.get("/visits/:visitId/comments", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const v = await visibleVisit(userId, req.params.visitId);
  if (!v) return res.status(404).json({ error: "That visit isn't there any more." });
  const [blocked, hidden, rows] = await Promise.all([
    blockedIds(userId),
    hiddenComments([v.id]),
    prisma.visitComment.findMany({
      where: { visitId: v.id }, orderBy: { createdAt: "asc" }, take: 200,
      include: { user: { select: { id: true, displayName: true, avatarAt: true, bannedAt: true } } },
    }),
  ]);
  const hide = new Set(hidden.map((h) => h.id));
  // When a comment was written says roughly when the visit was, so only friends get it.
  const near = await closeness(userId, v.userId), close = near === "self" || near === "friend";
  res.json({
    comments: rows.filter((c) => !blocked.has(c.userId) && !hide.has(c.id) && !c.user.bannedAt).map((c) => ({
      id: close ? c.id : mask(c.id), by: person(c.user), text: c.text, ...(close ? { createdAt: c.createdAt, editedAt: c.editedAt } : {}),
      mine: c.userId === userId, canDelete: c.userId === userId || v.userId === userId,
    })),
  });
});

visitsSocialRouter.post("/visits/:visitId/comments", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ text: z.string().trim().min(1).max(280) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Comments are 1 to 280 characters." });
  if (isObjectionable(body.data.text)) return res.status(400).json(BLOCKED);
  if (!commentTries.take(userId)) return res.status(429).json(TOO_MANY);
  if (await isBanned(userId)) return res.status(403).json(BANNED);
  const v = await visibleVisit(userId, req.params.visitId);
  if (!v) return res.status(404).json({ error: "That visit isn't there any more." });
  const c = await prisma.visitComment.create({
    data: { visitId: v.id, userId, text: body.data.text },
    include: { user: { select: { id: true, displayName: true, avatarAt: true } } },
  });
  // The owner hears about it; so does everyone else who commented (a conversation), once an hour per visit each.
  const others = await prisma.visitComment.findMany({ where: { visitId: v.id, userId: { not: userId } }, select: { userId: true }, distinct: ["userId"] });
  const to = new Set([v.userId, ...others.map((o) => o.userId)]);
  to.delete(userId);
  const blocked = await blockedIds(userId);
  const quote = body.data.text.length > 90 ? `${body.data.text.slice(0, 87)}...` : body.data.text;
  for (const t of to) {
    // Somebody who commented and can't see the visit any more (unfriended, removed, gone private, Just me) hears nothing.
    if (blocked.has(t) || !(await visibleVisit(t, v.id)) || !pushOnce.take(`comment:${v.id}:${t}`)) continue;
    const near = await closeness(t, v.userId);
    void pushToUser(t, (l) => pushText.comment(firstOf(c.user.displayName, l), v.customName?.trim() || yourSpot[l], t !== v.userId, quote, l), { thread: "visit-social", kind: "comment", collapseId: `comment-${near === "self" || near === "friend" ? v.id : mask(v.id)}`.slice(0, 64),
      data: { visitId: near === "self" || near === "friend" ? v.id : mask(v.id), ownerId: v.userId }, from: userId });
  }
  res.status(201).json({ comment: { id: c.id, by: person(c.user), text: c.text, createdAt: c.createdAt, mine: true, canDelete: true } });
});

visitsSocialRouter.delete("/comments/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const c = await prisma.visitComment.findUnique({ where: { id: req.params.id }, select: { id: true, userId: true, visit: { select: { userId: true } } } });
  if (!c) return res.status(204).end();
  if (c.userId !== userId && c.visit.userId !== userId) return res.status(403).json({ error: "Only the person who wrote it, or the visit's owner, can delete it." });
  await prisma.visitComment.delete({ where: { id: c.id } });
  res.status(204).end();
});

/** Edit your own comment. Same rules as writing one. */
visitsSocialRouter.patch("/comments/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ text: z.string().trim().min(1).max(280) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Comments are 1 to 280 characters." });
  if (isObjectionable(body.data.text)) return res.status(400).json(BLOCKED);
  if (!commentTries.take(userId)) return res.status(429).json(TOO_MANY);
  if (await isBanned(userId)) return res.status(403).json(BANNED);
  const c = await prisma.visitComment.findUnique({ where: { id: req.params.id }, select: { id: true, userId: true, visitId: true } });
  if (!c || !(await visibleVisit(userId, c.visitId))) return res.status(404).json({ error: "That comment isn't there any more." });
  if (c.userId !== userId) return res.status(403).json({ error: "Only the person who wrote it can edit it." });
  const u = await prisma.visitComment.update({
    where: { id: c.id }, data: { text: body.data.text, editedAt: new Date() },
    include: { user: { select: { id: true, displayName: true, avatarAt: true } } },
  });
  res.json({ comment: { id: u.id, by: person(u.user), text: u.text, createdAt: u.createdAt, editedAt: u.editedAt, mine: true, canDelete: true } });
});

// ---------- Q8 Closed for good ----------

const closedBody = z.object({
  key: z.string().trim().min(1).max(200),
  name: z.string().trim().min(1).max(200),
});

visitsSocialRouter.post("/places/closed", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = closedBody.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  if (!closedTries.take(userId)) return res.status(429).json(TOO_MANY);
  await prisma.closedFlag.upsert({
    where: { placeKey_userId: { placeKey: body.data.key, userId } },
    create: { placeKey: body.data.key, userId, name: body.data.name }, update: {},
  });
  const flags = await prisma.closedFlag.count({ where: { placeKey: body.data.key } });
  res.json({ closed: flags >= CLOSED_AFTER, flags });
});

/** Changed your mind ("it reopened"): takes your flag back. */
visitsSocialRouter.delete("/places/closed", requireAuth, async (req, res) => {
  const key = typeof req.query.key === "string" ? req.query.key : "";
  await prisma.closedFlag.deleteMany({ where: { placeKey: key, userId: me(req).userId } });
  res.status(204).end();
});

visitsSocialRouter.post("/places/closed/check", requireAuth, async (req, res) => {
  const body = z.object({ keys: z.array(z.string().max(200)).max(500) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Couldn't read the places." });
  res.json({ closed: [...(await closedKeys(body.data.keys))], mine: (await prisma.closedFlag.findMany({ where: { userId: me(req).userId, placeKey: { in: body.data.keys } }, select: { placeKey: true } })).map((f) => f.placeKey) });
});

/** Of these place keys, the ones at least two people say have closed for good. */
export async function closedKeys(keys: string[]): Promise<Set<string>> {
  if (keys.length === 0) return new Set();
  const rows = await prisma.closedFlag.groupBy({ by: ["placeKey"], where: { placeKey: { in: keys } }, _count: { userId: true } });
  return new Set(rows.filter((r) => r._count.userId >= CLOSED_AFTER).map((r) => r.placeKey));
}
