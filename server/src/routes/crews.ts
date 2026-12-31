import { NOT_REPORTED } from "../lib/moderation.js";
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
import { crewLinksClosed, LINKS_CLOSED } from "../lib/chatDoor.js";
import { leaveCrewChat, placeNameOf } from "../lib/chats.js";
import { crewLinkExpired, crewLinkExpires, crewToken, crewUrl } from "../lib/crewLinks.js";

/**
 * R1 Crews: a named group of friends who eat out together. Shared want-to-go list, a group map of members' visits
 * (only members the viewer is friends with, who share their visits), a group taste match, and whose turn to pick.
 * Anyone in a crew can add their own friends; nobody blocked either way by an existing member can be added.
 * Whoever started it (the first one still in it) can take somebody out, and only they can bring that person back.
 * Its chat is in chats.ts: being in the crew doesn't put anyone in it.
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
const personSelect = { id: true, displayName: true, avatarAt: true, bannedAt: true } as const;
const firstName = (n: string | null | undefined) => (n ?? "").trim().split(/\s+/)[0] || "A friend";

async function friendIds(userId: string): Promise<Set<string>> {
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
    select: { requesterId: true, addresseeId: true },
  });
  return new Set(rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)));
}

/** Whoever started the crew, or the first one still in it: the one who can take people out. */
const starterOf = (members: { userId: string; user: { bannedAt: Date | null } }[]) => members.find((m) => !m.user.bannedAt)?.userId ?? null;

/** The people `adder` may put in a crew: their own friends, nobody blocked by either side or by anyone already in. */
async function addable(adder: string, ids: string[], existing: string[]): Promise<string[]> {
  const friends = await friendIds(adder);
  const out: string[] = [];
  // Someone banned is out of sight in here (lib/social.ts): who they know doesn't keep anybody out.
  const banned = new Set((await prisma.user.findMany({ where: { id: { in: existing }, bannedAt: { not: null } }, select: { id: true } })).map((u) => u.id));
  const blockSets = await Promise.all([adder, ...existing.filter((id) => !banned.has(id))].map((id) => blockedIds(id)));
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
      members: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], include: { user: { select: { ...personSelect, shareVisits: true } } } },
      places: { orderBy: { createdAt: "desc" } },
    },
  });
  if (!crew || !crew.members.some((m) => m.userId === viewer)) return null;
  return crew;
}

type Seat = { user: { bannedAt: Date | null } };
const seatAt = <M>(members: M[], turn: number) => members[((turn % members.length) + members.length) % members.length];

/** The turn, moved past anyone who's banned: nobody waits for someone they can't see. */
function turnNow(members: Seat[], turn: number): number {
  for (let i = 0; i < members.length; i++) if (!seatAt(members, turn + i).user.bannedAt) return turn + i;
  return turn;
}

function nextPicker<M extends Seat>(members: M[], turn: number): M | null {
  return members.length ? seatAt(members, turnNow(members, turn)) : null;
}

/**
 * People came or went: the turn stays with whoever has it, and goes to the next one when it's them who left. `turn` counts
 * through the members, so with one more or one fewer it used to point at somebody else. The crew's row must be held.
 */
async function keepTurn(tx: Prisma.TransactionClient, crewId: string, change: () => Promise<unknown>) {
  const order = () => tx.crewMember.findMany({ where: { crewId }, orderBy: [{ position: "asc" }, { createdAt: "asc" }], select: { userId: true } });
  const crew = await tx.crew.findUnique({ where: { id: crewId }, select: { turn: true } });
  const before = await order();
  await change();
  const after = await order();
  if (!crew || !before.length || !after.length) return;
  const at = ((crew.turn % before.length) + before.length) % before.length;
  // Whoever has it, or the first after them who's still here.
  const has = [...before.slice(at), ...before.slice(0, at)].find((m) => after.some((a) => a.userId === m.userId));
  const turn = Math.max(0, after.findIndex((m) => m.userId === has?.userId));
  if (turn !== crew.turn) await tx.crew.update({ where: { id: crewId }, data: { turn } });
}
const hold = (tx: Prisma.TransactionClient, crewId: string) => tx.$queryRaw`SELECT id FROM "Crew" WHERE id = ${crewId} FOR UPDATE`;

const crewName = z.string().trim().min(1).max(40);

crewsRouter.get("/crews", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const crews = await prisma.crew.findMany({
    where: { members: { some: { userId } } },
    orderBy: { updatedAt: "desc" },
    include: {
      members: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], include: { user: { select: personSelect } } },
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
    where: { verdict: { not: null }, OR: [{ userId }, { userId: { in: visible.filter((id) => id !== userId) }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(userId) }] },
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
    // Yours to run: you can take somebody out.
    yours: starterOf(crew.members) === userId,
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
  const starter = starterOf(crew.members) === userId;
  if (body.data.removeIds.length && !starter) return res.status(403).json({ error: "Only whoever started the crew can take someone out." });
  const out = body.data.removeIds.filter((id) => id !== userId && existing.includes(id));
  // Somebody who was taken out only comes back through whoever started the crew.
  const outs = starter ? new Set<string>() : new Set((await prisma.crewOut.findMany({ where: { crewId: crew.id }, select: { userId: true } })).map((o) => o.userId));
  const add = (await addable(userId, body.data.addIds, existing)).filter((id) => !outs.has(id)).slice(0, Math.max(0, MAX_MEMBERS - existing.length));
  const last = Math.max(-1, ...crew.members.map((m) => m.position));
  await prisma.$transaction(async (tx) => {
    await hold(tx, crew.id);
    if (out.length) {
      await keepTurn(tx, crew.id, () => tx.crewMember.deleteMany({ where: { crewId: crew.id, userId: { in: out } } }));
      await tx.crewLink.deleteMany({ where: { crewId: crew.id, invitedById: { in: out } } });
      await tx.crewOut.createMany({ data: out.map((userId) => ({ crewId: crew.id, userId })), skipDuplicates: true });
      for (const id of out) await leaveCrewChat(tx, crew.id, id);
    }
    if (starter && add.length) await tx.crewOut.deleteMany({ where: { crewId: crew.id, userId: { in: add } } });
    await keepTurn(tx, crew.id, () => tx.crew.update({
      where: { id: crew.id },
      data: {
        ...(body.data.name ? { name: body.data.name } : {}),
        members: { create: add.map((id, i) => ({ userId: id, position: last + 1 + i })) },
      },
    }));
  });
  const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
  for (const id of add) {
    void pushToUser(id, (l) => pushText.crew(firstOf(from?.displayName, l), body.data.name ?? crew.name, l),
      { thread: "crews", kind: "crew", collapseId: `crew-${crew.id}`, data: { crewId: crew.id }, from: userId });
  }
  res.json({ added: add.length, removed: out.length });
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
  // Before the answer, so whoever opens the chat straight after sees the line.
  if (!crew.places.some((p) => p.placeKey === body.data.placeKey)) await saidInChat(crew.id, userId, body.data.place).catch((e) => console.error("crew list line", e));
  res.status(204).end();
});

/** "Dan put Red Frog on the list", in the crew's chat, when Dan is in it. A quiet line: nobody is alerted. */
async function saidInChat(crewId: string, userId: string, place: unknown) {
  const name = placeNameOf(place);
  if (!name || isObjectionable(name)) return;
  const room = await prisma.chatRoom.findFirst({ where: { crewId, seats: { some: { userId } } }, select: { id: true } });
  if (!room) return;
  await prisma.$transaction([
    prisma.chatRoom.update({ where: { id: room.id }, data: { rev: { increment: 1 } } }),
    prisma.chatMessage.create({ data: { id: `list-${crypto.randomUUID()}`, roomId: room.id, userId, kind: "list", text: name } }),
  ]);
}

crewsRouter.delete("/crews/:id/list/:key", requireAuth, async (req, res) => {
  const crew = await loadCrew(req.params.id, me(req).userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  await prisma.crewPlace.deleteMany({ where: { crewId: crew.id, placeKey: req.params.key } });
  res.status(204).end();
});

/** Who last said "Picked" in a crew, and when. Kept here only: it matters for half a minute. */
const lastPicked = new Map<string, { by: string; at: number }>();
const SAME_PICK_MS = 30_000;

/**
 * Whoever's turn it was picked: the turn moves to the next person. Two people at one table both tap it, and the second phone
 * still shows the turn that's over: that's the same pick, so nobody is skipped. The app says whose turn it showed (`was`);
 * before 1.3.6 it doesn't, and then two people within half a minute are taken for one pick.
 */
crewsRouter.post("/crews/:id/picked", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const crew = await loadCrew(req.params.id, userId);
  if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
  const was = z.string().max(100).safeParse((req.body as { was?: unknown } | undefined)?.was).data;
  const at = Date.now(), last = lastPicked.get(crew.id);
  const again = !was && !!last && last.by !== userId && at - last.at < SAME_PICK_MS;
  if (!again) lastPicked.set(crew.id, { by: userId, at });
  if (lastPicked.size > 1000) for (const [id, p] of lastPicked) if (at - p.at >= SAME_PICK_MS) lastPicked.delete(id);
  const pick = await prisma.$transaction(async (tx) => {
    await hold(tx, crew.id);
    const now = await tx.crew.findUnique({ where: { id: crew.id }, include: { members: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], include: { user: { select: personSelect } } } } });
    if (!now) return null;
    const turn = turnNow(now.members, now.turn);
    const has = nextPicker(now.members, turn);
    if (again || (was && has?.userId !== was)) return has;
    await tx.crew.update({ where: { id: crew.id }, data: { turn: turn + 1 } });
    return nextPicker(now.members, turn + 1);
  });
  res.json({ nextPicker: pick ? person(pick.user) : null });
});

crewsRouter.post("/crews/:id/leave", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.$transaction(async (tx) => {
    await hold(tx, req.params.id);
    await keepTurn(tx, req.params.id, () => tx.crewMember.deleteMany({ where: { crewId: req.params.id, userId } }));
    await leaveCrewChat(tx, req.params.id, userId);
  });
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
  if (await crewLinksClosed(req)) return res.status(403).json(LINKS_CLOSED);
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
    include: { invitedBy: { select: { id: true, displayName: true, avatarAt: true, bannedAt: true } }, crew: { include: { members: { select: { userId: true, user: { select: { bannedAt: true } } } } } } },
  }) : null;
  return link && !link.invitedBy.bannedAt && !crewLinkExpired(link) && link.crew.members.some((m) => m.userId === link.invitedById) ? link : null;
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
  // 404, as for a link that has run out: every version of the app then makes a plain invite of it, friends with whoever sent it.
  if (await crewLinksClosed(req)) return res.status(404).json(LINKS_CLOSED);
  const link = await liveLink(req.params.token);
  if (!link) return res.status(404).json(LINK_GONE);
  const { crew, invitedBy } = link;
  const already = crew.members.some((m) => m.userId === userId);
  const done = (joined: boolean) => res.json({ crewId: crew.id, name: crew.name, friend: person(invitedBy), joined });
  if (invitedBy.id === userId) return done(false);
  const [blocked, out] = await Promise.all([blockedIds(userId), prisma.crewOut.count({ where: { crewId: crew.id, userId } })]);
  if (out || blocked.has(invitedBy.id) || (!already && crew.members.some((m) => blocked.has(m.userId) && !m.user.bannedAt))) return res.status(404).json(LINK_GONE);

  let joined = false;
  if (!already) {
    if ((await prisma.crewMember.count({ where: { userId } })) >= MAX_CREWS) return res.status(400).json({ error: `You're in ${MAX_CREWS} crews already. Leave one first.` });
    // The crew's row is held while counting, so a whole group chat tapping at once can't overfill it.
    const result = await prisma.$transaction(async (tx) => {
      await hold(tx, crew.id);
      const now = await tx.crewMember.findMany({ where: { crewId: crew.id }, select: { userId: true, position: true } });
      if (now.some((m) => m.userId === userId)) return "in" as const;
      if (now.length === 0) return "gone" as const;
      if (now.length >= MAX_MEMBERS) return "full" as const;
      await keepTurn(tx, crew.id, () => tx.crewMember.create({ data: { crewId: crew.id, userId, position: Math.max(...now.map((m) => m.position)) + 1 } }));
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
