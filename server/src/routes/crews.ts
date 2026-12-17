import { Router, type Request } from "express";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { pushToUser } from "../lib/push.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { compareTaste, MIN_SHARED } from "../lib/tasteTwin.js";
import { serializeVisit } from "./native.js";
import { firstOf, pushText } from "../lib/pushText.js";

/**
 * R1 Crews: a named group of friends who eat out together. Shared want-to-go list, a group map of members' visits
 * (only members the viewer is friends with, who share their visits), a group taste match, and whose turn to pick.
 * Anyone in a crew can add their own friends; nobody blocked either way by an existing member can be added.
 * Mounted under /native.
 */
export const crewsRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const crewTries = slidingWindow(30, 24 * 3_600_000, "crews.tries");
const MAX_MEMBERS = 20;
const MAX_CREWS = 30;

const person = (u: { id: string; displayName: string | null; avatarAt?: Date | null }) =>
  ({ id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null });
const firstName = (n: string | null | undefined) => (n ?? "").trim().split(/\s+/)[0] || "A friend";

async function friendIds(userId: string): Promise<Set<string>> {
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
    select: { requesterId: true, addresseeId: true },
  });
  return new Set(rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)));
}

/** The people `adder` may put in a crew: their own friends, nobody blocked by either side or by anyone already in. */
async function addable(adder: string, ids: string[], existing: string[]): Promise<string[]> {
  const friends = await friendIds(adder);
  const out: string[] = [];
  const blockSets = await Promise.all([adder, ...existing].map((id) => blockedIds(id)));
  for (const id of new Set(ids)) {
    if (id === adder || !friends.has(id) || existing.includes(id)) continue;
    if (blockSets.some((b) => b.has(id))) continue;
    out.push(id);
  }
  return out;
}

async function loadCrew(crewId: string, viewer: string) {
  const crew = await prisma.crew.findUnique({
    where: { id: crewId },
    include: {
      members: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], include: { user: { select: { id: true, displayName: true, avatarAt: true, shareVisits: true } } } },
      places: { orderBy: { createdAt: "desc" } },
    },
  });
  if (!crew || !crew.members.some((m) => m.userId === viewer)) return null;
  return crew;
}

function nextPicker<M>(members: M[], turn: number): M | null {
  return members.length ? members[((turn % members.length) + members.length) % members.length] : null;
}

const crewName = z.string().trim().min(1).max(40);

crewsRouter.get("/crews", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const crews = await prisma.crew.findMany({
    where: { members: { some: { userId } } },
    orderBy: { updatedAt: "desc" },
    include: {
      members: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], include: { user: { select: { id: true, displayName: true, avatarAt: true } } } },
      _count: { select: { places: true } },
    },
  });
  const blocked = await blockedIds(userId);
  res.json({
    crews: crews.map((c) => {
      const members = c.members.filter((m) => !blocked.has(m.userId));
      const pick = nextPicker(c.members, c.turn);
      return { id: c.id, name: c.name, members: members.map((m) => person(m.user)), places: c._count.places, nextPicker: pick ? person(pick.user) : null };
    }),
  });
});

crewsRouter.post("/crews", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ name: crewName, memberIds: z.array(z.string().max(100)).max(MAX_MEMBERS - 1) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Give the crew a name and pick some friends." });
  if (isObjectionable(body.data.name)) return res.status(400).json(BLOCKED);
  if (!crewTries.take(userId)) return res.status(429).json(TOO_MANY);
  if ((await prisma.crewMember.count({ where: { userId } })) >= MAX_CREWS) return res.status(400).json({ error: `You're in ${MAX_CREWS} crews already. Leave one first.` });
  const ids = await addable(userId, body.data.memberIds, []);
  if (ids.length === 0) return res.status(400).json({ error: "Add at least one friend." });
  const crew = await prisma.crew.create({
    data: { name: body.data.name, members: { create: [userId, ...ids].map((id, position) => ({ userId: id, position })) } },
  });
  const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
  for (const id of ids) {
    void pushToUser(id, (l) => pushText.crew(firstOf(from?.displayName, l), crew.name, l),
      { thread: "crews", kind: "crew", collapseId: `crew-${crew.id}`, data: { crewId: crew.id }, from: userId });
  }
  res.status(201).json({ id: crew.id });
});

crewsRouter.get("/crews/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const crew = await loadCrew(req.params.id, userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  const [blocked, friends] = await Promise.all([blockedIds(userId), friendIds(userId)]);
  const members = crew.members.filter((m) => !blocked.has(m.userId));
  // The map and the match use members the viewer can already see: themselves, and friends who share their visits.
  const visible = members.filter((m) => m.userId === userId || (friends.has(m.userId) && m.user.shareVisits)).map((m) => m.userId);
  const visits = await prisma.visitEntry.findMany({
    // Others never see "just me" visits; your own count for you.
    where: { verdict: { not: null }, OR: [{ userId }, { userId: { in: visible.filter((id) => id !== userId) }, justMe: false }] },
    orderBy: { visitDate: "desc" },
    take: 1500,
  });
  const byUser = new Map<string, typeof visits>();
  for (const v of visits) byUser.set(v.userId, [...(byUser.get(v.userId) ?? []), v]);
  // Group taste: the average agreement over every pair with enough places in common.
  const scores: number[] = [];
  for (let i = 0; i < visible.length; i++) for (let j = i + 1; j < visible.length; j++) {
    const m = compareTaste(byUser.get(visible[i]) ?? [], byUser.get(visible[j]) ?? []);
    if (m.shared >= MIN_SHARED) scores.push(m.agreement);
  }
  const pick = nextPicker(crew.members, crew.turn);
  res.json({
    id: crew.id,
    name: crew.name,
    members: members.map((m) => person(m.user)),
    nextPicker: pick ? person(pick.user) : null,
    list: crew.places.map((p) => ({ placeKey: p.placeKey, place: p.place, addedBy: p.addedById })),
    map: visits.slice(0, 600).map((v) => ({ by: v.userId, verdict: v.verdict, visitDate: v.visitDate, place: serializeVisit(v).place })),
    match: scores.length ? { agreement: Math.round(scores.reduce((a, b) => a + b, 0) / scores.length), pairs: scores.length } : null,
  });
});

crewsRouter.put("/crews/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ name: crewName.optional(), addIds: z.array(z.string().max(100)).max(MAX_MEMBERS).default([]), removeIds: z.array(z.string().max(100)).max(MAX_MEMBERS).default([]) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check the crew details." });
  if (body.data.name && isObjectionable(body.data.name)) return res.status(400).json(BLOCKED);
  const crew = await loadCrew(req.params.id, userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  const existing = crew.members.map((m) => m.userId);
  const add = (await addable(userId, body.data.addIds, existing)).slice(0, Math.max(0, MAX_MEMBERS - existing.length));
  // Nobody removes anyone else: people leave a crew themselves (POST /crews/:id/leave). removeIds is accepted and
  // ignored, so a later app can offer it without a server change.
  await prisma.crew.update({
    where: { id: crew.id },
    data: {
      ...(body.data.name ? { name: body.data.name } : {}),
      members: { create: add.map((id, i) => ({ userId: id, position: existing.length + i })) },
    },
  });
  const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
  for (const id of add) {
    void pushToUser(id, (l) => pushText.crew(firstOf(from?.displayName, l), body.data.name ?? crew.name, l),
      { thread: "crews", kind: "crew", collapseId: `crew-${crew.id}`, data: { crewId: crew.id }, from: userId });
  }
  res.json({ added: add.length });
});

crewsRouter.post("/crews/:id/list", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ placeKey: z.string().trim().min(1).max(200), place: z.record(z.unknown()) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  const crew = await loadCrew(req.params.id, userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  if (crew.places.length >= 300) return res.status(400).json({ error: "The crew list is full (300 places)." });
  await prisma.crewPlace.upsert({
    where: { crewId_placeKey: { crewId: crew.id, placeKey: body.data.placeKey } },
    create: { crewId: crew.id, placeKey: body.data.placeKey, place: body.data.place as object, addedById: userId },
    update: {},
  });
  await prisma.crew.update({ where: { id: crew.id }, data: { updatedAt: new Date() } });
  res.status(204).end();
});

crewsRouter.delete("/crews/:id/list/:key", requireAuth, async (req, res) => {
  const crew = await loadCrew(req.params.id, me(req).userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  await prisma.crewPlace.deleteMany({ where: { crewId: crew.id, placeKey: req.params.key } });
  res.status(204).end();
});

/** Whoever's turn it was picked: the turn moves to the next person. */
crewsRouter.post("/crews/:id/picked", requireAuth, async (req, res) => {
  const crew = await loadCrew(req.params.id, me(req).userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  const updated = await prisma.crew.update({ where: { id: crew.id }, data: { turn: { increment: 1 } } });
  const pick = nextPicker(crew.members, updated.turn);
  res.json({ nextPicker: pick ? person(pick.user) : null });
});

crewsRouter.post("/crews/:id/leave", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.crewMember.deleteMany({ where: { crewId: req.params.id, userId } });
  const left = await prisma.crewMember.count({ where: { crewId: req.params.id } });
  if (left === 0) await prisma.crew.deleteMany({ where: { id: req.params.id } });
  res.status(204).end();
});
