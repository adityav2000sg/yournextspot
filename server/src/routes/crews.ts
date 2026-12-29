import crypto from "node:crypto";
import { Router, type Request } from "express";
import { Prisma } from "@prisma/client";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { sealedFor } from "../lib/sealed.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { befriend, blockedIds } from "../lib/social.js";
import { pushFriendEvent, pushToUser } from "../lib/push.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { compareTaste, MIN_SHARED } from "../lib/tasteTwin.js";
import { serializeVisit } from "./native.js";
import { firstOf, pushText } from "../lib/pushText.js";
import { env } from "../env.js";
import { inviteKey } from "../lib/inviteKey.js";
import { firstNameOf, inviteMisses } from "../lib/inviteLookup.js";
import { creditInvite, invitedCountOf } from "../lib/invites.js";
import { crewLinkExpired, crewLinkExpires, crewToken, crewUrl } from "../lib/crewLinks.js";

/**
 * R1 Crews: a named group of friends who eat out together. Shared want-to-go list, a group map of members' visits
 * (only members the viewer is friends with, who share their visits), a group taste match, and whose turn to pick.
 * Anyone in a crew can add their own friends; nobody blocked either way by an existing member can be added.
 * A crew link (POST /crews/:id/link) brings in people who aren't friends yet: opening one is saying yes to its sender.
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
  const body = z.object({ name: crewName, memberIds: z.array(z.string().max(100)).max(MAX_MEMBERS - 1), link: z.boolean().optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Give the crew a name and pick some friends." });
  if (isObjectionable(body.data.name)) return res.status(400).json(BLOCKED);
  if (!crewTries.take(userId)) return res.status(429).json(TOO_MANY);
  if ((await prisma.crewMember.count({ where: { userId } })) >= MAX_CREWS) return res.status(400).json({ error: `You're in ${MAX_CREWS} crews already. Leave one first.` });
  const ids = await addable(userId, body.data.memberIds, []);
  // With `link`, a crew can start with just you: the link brings everyone else.
  if (ids.length === 0 && !body.data.link) return res.status(400).json({ error: "Add at least one friend." });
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
    where: { verdict: { not: null }, OR: [{ userId }, { userId: { in: visible.filter((id) => id !== userId) }, justMe: false, NOT: sealedFor(userId) }] },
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
  await prisma.crewLink.deleteMany({ where: { crewId: req.params.id, invitedById: userId } });
  const left = await prisma.crewMember.count({ where: { crewId: req.params.id } });
  if (left === 0) await prisma.crew.deleteMany({ where: { id: req.params.id } });
  res.status(204).end();
});

// ---------- Crew links: one link for the whole group chat ----------

const linkTries = slidingWindow(60, 24 * 3_600_000, "crews.linkTries");
const joinTries = slidingWindow(40, 24 * 3_600_000, "crews.joinTries");
const LINK_GONE = { error: "This crew link has run out. Ask whoever sent it for a new one." };

/** Your link into this crew: the same one each time until it runs out. */
crewsRouter.post("/crews/:id/link", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const crew = await loadCrew(req.params.id, userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { friendCode: true, inviteCode: true } });
  const code = user.friendCode ?? user.inviteCode;
  if (!code) return res.status(409).json({ error: "Open your profile once, then try again." });
  const mine = { crewId_invitedById: { crewId: crew.id, invitedById: userId } };
  let link = await prisma.crewLink.findUnique({ where: mine });
  if (!link || crewLinkExpired(link)) {
    if (!linkTries.take(userId)) return res.status(429).json(TOO_MANY);
    if (link) await prisma.crewLink.deleteMany({ where: { token: link.token } });
    try {
      link = await prisma.crewLink.create({ data: { token: crypto.randomBytes(12).toString("base64url"), crewId: crew.id, invitedById: userId } });
    } catch (e) {
      // Two taps at once: the other one made it.
      if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
      link = await prisma.crewLink.findUniqueOrThrow({ where: mine });
    }
  }
  const url = crewUrl(env.publicWebBase, code, inviteKey(userId), link.token);
  res.json({ url, text: `Join "${crew.name}" on Chili: one list and one map of everywhere we eat and drink, and whose turn it is to pick. ${url}`, expiresAt: crewLinkExpires(link) });
});

/** Turns off every link into this crew, whoever sent it. Any member can. */
crewsRouter.delete("/crews/:id/link", requireAuth, async (req, res) => {
  const crew = await loadCrew(req.params.id, me(req).userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  await prisma.crewLink.deleteMany({ where: { crewId: crew.id } });
  res.status(204).end();
});

/** A link that still works: not run out, and its sender is still in the crew. */
async function liveLink(raw: unknown) {
  const token = crewToken(raw);
  const link = token ? await prisma.crewLink.findUnique({
    where: { token },
    include: { invitedBy: { select: { id: true, displayName: true, avatarAt: true } }, crew: { include: { members: { select: { userId: true } } } } },
  }) : null;
  return link && !crewLinkExpired(link) && link.crew.members.some((m) => m.userId === link.invitedById) ? link : null;
}

/** What the invite page and the app's first screen show before sign-in: the crew's name, its size and who sent it. */
export async function crewLinkPeek(raw: unknown, ip: string): Promise<{ crew: { name: string; count: number }; inviterId: string; inviter: string | null } | null> {
  if (!inviteMisses.allowed(ip)) return null;
  const link = await liveLink(raw);
  if (!link) { inviteMisses.hit(ip); return null; }
  return { crew: { name: link.crew.name, count: link.crew.members.length }, inviterId: link.invitedById, inviter: firstNameOf(link.invitedBy.displayName) };
}

crewsRouter.get("/crew-links/:token", async (req, res) => {
  const peek = await crewLinkPeek(req.params.token, req.ip || "unknown");
  res.set("Cache-Control", "no-store");
  if (!peek) return res.status(404).json(LINK_GONE);
  res.json({ crew: peek.crew, inviter: peek.inviter });
});

/**
 * Opening a crew link, signed in: you're friends with whoever sent it (as with their invite link) and in the crew.
 * Nobody else in the crew becomes your friend by it. Someone blocked either way by a member can't join, and isn't told why.
 */
crewsRouter.post("/crew-links/:token/join", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!joinTries.take(userId)) return res.status(429).json(TOO_MANY);
  const link = await liveLink(req.params.token);
  if (!link) return res.status(404).json(LINK_GONE);
  const { crew, invitedBy } = link;
  const already = crew.members.some((m) => m.userId === userId);
  const done = (joined: boolean) => res.json({ crewId: crew.id, name: crew.name, friend: person(invitedBy), joined });
  if (invitedBy.id === userId) return done(false);
  const blocked = await blockedIds(userId);
  if (blocked.has(invitedBy.id) || (!already && crew.members.some((m) => blocked.has(m.userId)))) return res.status(404).json(LINK_GONE);

  let joined = false;
  if (!already) {
    if ((await prisma.crewMember.count({ where: { userId } })) >= MAX_CREWS) return res.status(400).json({ error: `You're in ${MAX_CREWS} crews already. Leave one first.` });
    // The crew's row is held while counting, so a whole group chat tapping at once can't overfill it.
    const result = await prisma.$transaction(async (tx) => {
      await tx.$queryRaw`SELECT id FROM "Crew" WHERE id = ${crew.id} FOR UPDATE`;
      const now = await tx.crewMember.findMany({ where: { crewId: crew.id }, select: { userId: true, position: true } });
      if (now.some((m) => m.userId === userId)) return "in" as const;
      if (now.length === 0) return "gone" as const;
      if (now.length >= MAX_MEMBERS) return "full" as const;
      await tx.crewMember.create({ data: { crewId: crew.id, userId, position: Math.max(...now.map((m) => m.position)) + 1 } });
      await tx.crew.update({ where: { id: crew.id }, data: { updatedAt: new Date() } });
      return "joined" as const;
    });
    if (result === "gone") return res.status(404).json(LINK_GONE);
    if (result === "full") return res.status(409).json({ error: `${crew.name} is full: a crew holds ${MAX_MEMBERS} people.` });
    joined = result === "joined";
  }

  const newFriends = await befriend(invitedBy.id, userId);
  const isNew = await creditInvite(userId, invitedBy.id);
  if (joined) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    void pushToUser(invitedBy.id, (l) => pushText.crewJoined(firstOf(from?.displayName, l), crew.name, l),
      { thread: "crews", kind: "crew", collapseId: `crew-joined-${crew.id}-${userId}`, data: { crewId: crew.id }, from: userId });
    // Activity keeps "added you"; the alert above already said it, so no second one.
    if (newFriends) await prisma.activityNote.create({ data: { userId: invitedBy.id, kind: "added", byId: userId } }).catch(() => {});
  } else if (newFriends) void pushFriendEvent(invitedBy.id, userId, "added", isNew ? await invitedCountOf(invitedBy.id).catch(() => 0) : 0);
  done(joined);
});
