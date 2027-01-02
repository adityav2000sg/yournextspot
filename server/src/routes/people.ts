import { addedToYours } from "../lib/addedTo.js";
import { Router, type Request } from "express";
import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { mask } from "../lib/mask.js";
import { env } from "../env.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { asAccount, relations } from "../lib/follows.js";
import { blockedIds } from "../lib/social.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { cleanUsername, usernameIdeas, usernameProblem } from "../lib/usernames.js";
import { tellEditors, usernameTaken } from "../lib/usernameRequests.js";
import { foundingGrant } from "../lib/foundingCreators.js";
import { refreshPro } from "../lib/pro.js";
import { isObjectionable } from "../lib/wordFilter.js";
import { pushToUser } from "../lib/push.js";
import { pushText } from "../lib/pushText.js";
import { visibleVisit } from "./visitsSocial.js";
import { ledCount, ledList } from "../lib/ledTo.js";
import { visitPlace } from "../lib/friendStats.js";

/**
 * 1.3.5 social basics, mounted under /native: Activity (who liked, commented, asked, said yes, tagged you), mute,
 * @username search, and the founder's No. 0001.
 */
export const peopleRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const isAdmin = (req: Request) => env.adminEmails.includes((me(req).email ?? "").toLowerCase());

type U = { id: string; displayName: string | null; avatarAt: Date | null; username: string | null };
const userSelect = { id: true, displayName: true, avatarAt: true, username: true } as const;
const person = (u: U) => ({
  id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null, ...(u.username ? { username: u.username } : {}),
});

// ---------- Activity ----------

export type ActivityKind = "like" | "comment" | "reply" | "request" | "yes" | "added" | "joined" | "outing" | "because" | "addedTo" | "tab" | "followed" | "followRequest" | "followYes";
type Item = { id: string; kind: ActivityKind; by: U; visitId?: string; visitOwnerId?: string; outingId?: string; placeName?: string; text?: string; createdAt: Date };

const PAGE = 50;

/** Newest first, one page, merged from every source. Pure, for tests. */
export function mergeActivity(lists: Item[][], blocked: Set<string>, banned: Set<string>, limit = PAGE): Item[] {
  return lists.flat()
    .filter((i) => !blocked.has(i.by.id) && !banned.has(i.by.id))
    .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime() || a.id.localeCompare(b.id))
    .slice(0, limit);
}

const placeNameOf = (place: Prisma.JsonValue | null | undefined) =>
  place && typeof place === "object" && !Array.isArray(place) && typeof (place as { name?: unknown }).name === "string" ? (place as { name: string }).name : undefined;

/**
 * GET /activity?before=<iso>: what happened to you, newest first. `unseen` counts items newer than your last
 * POST /activity/seen. Anyone blocked either way, and banned accounts, are left out.
 */
peopleRouter.get("/activity", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const beforeQ = typeof req.query.before === "string" ? new Date(req.query.before) : null;
  const before = beforeQ && Number.isFinite(beforeQ.getTime()) ? beforeQ : null;
  const at = before ? { lt: before } : undefined;
  const [blocked, self] = await Promise.all([
    blockedIds(userId),
    prisma.user.findUnique({ where: { id: userId }, select: { activitySeenAt: true } }),
  ]);
  if (!self) return res.status(401).json({ error: "Account not found." });

  // Following news only for apps that know it (?follows=1), like "because" below.
  const follows = req.query.follows === "1";
  // A friend adding to your shared visit, and being sent the tab (?table=1).
  const table = req.query.table === "1";
  const skip = [...(follows ? [] : ["followed", "followYes"]), ...(table ? [] : ["tab"])];
  // Replies: comments on someone else's visit after you'd commented there.
  const myThreads = await prisma.visitComment.groupBy({
    by: ["visitId"], where: { userId, visit: { userId: { not: userId } } }, _min: { createdAt: true }, orderBy: { _min: { createdAt: "desc" } }, take: 200,
  });

  const [likes, comments, allReplies, requests, notes, outings] = await Promise.all([
    prisma.visitChili.findMany({
      where: { visit: { userId }, userId: { not: userId }, ...(at ? { createdAt: at } : {}) },
      include: { user: { select: userSelect }, visit: { select: { id: true, customName: true } } },
      orderBy: { createdAt: "desc" }, take: PAGE,
    }),
    prisma.visitComment.findMany({
      where: { visit: { userId }, userId: { not: userId }, ...(at ? { createdAt: at } : {}) },
      include: { user: { select: userSelect }, visit: { select: { id: true, customName: true } } },
      orderBy: { createdAt: "desc" }, take: PAGE,
    }),
    myThreads.length ? prisma.visitComment.findMany({
      where: {
        userId: { not: userId },
        visit: { justMe: false },
        OR: myThreads.map((t) => ({ visitId: t.visitId, createdAt: { gt: t._min.createdAt!, ...(before ? { lt: before } : {}) } })),
      },
      include: { user: { select: userSelect }, visit: { select: { id: true, userId: true, customName: true } } },
      orderBy: { createdAt: "desc" }, take: PAGE,
    }) : Promise.resolve([]),
    prisma.friendship.findMany({
      where: { addresseeId: userId, status: "pending", ...(at ? { createdAt: at } : {}) },
      include: { requester: { select: userSelect } },
      orderBy: { createdAt: "desc" }, take: PAGE,
    }),
    prisma.activityNote.findMany({ where: { userId, ...(skip.length ? { kind: { notIn: skip } } : {}), ...(at ? { createdAt: at } : {}) }, orderBy: { createdAt: "desc" }, take: PAGE }),
    prisma.outingMember.findMany({
      where: { userId, invitedById: { not: null }, status: { in: ["invited", "joined"] }, ...(at ? { createdAt: at } : {}) },
      include: { outing: { select: { id: true, place: true } } },
      orderBy: { createdAt: "desc" }, take: PAGE,
    }),
  ]);

  // Only on visits you can still see: unfriended, removed as a follower or gone private since, the talk goes on without you.
  const open = new Set((await Promise.all([...new Set(allReplies.map((c) => c.visitId))].map((id) => visibleVisit(userId, id)))).flatMap((v) => (v ? [v.id] : [])));
  const replies = allReplies.filter((c) => open.has(c.visitId));
  // "Because of you", for apps that know it (older ones would count it as new and show nothing).
  const led = req.query.because === "1" ? await ledList(userId, PAGE, before ?? undefined) : [];
  const added = table ? await addedToYours(userId, PAGE, before ?? undefined) : [];
  const asks = follows ? await prisma.follow.findMany({
    where: { followeeId: userId, status: "pending", ...(at ? { createdAt: at } : {}) },
    include: { follower: { select: userSelect } }, orderBy: { createdAt: "desc" }, take: PAGE,
  }) : [];
  const extraIds = [...new Set([...notes.map((n) => n.byId), ...outings.map((o) => o.invitedById!)])];
  const extra = new Map((await prisma.user.findMany({ where: { id: { in: extraIds } }, select: userSelect })).map((u) => [u.id, u]));

  const lists: Item[][] = [
    likes.map((l) => ({ id: `like:${l.visitId}:${l.userId}`, kind: "like" as const, by: l.user, visitId: l.visit.id, visitOwnerId: userId, placeName: l.visit.customName ?? undefined, createdAt: l.createdAt })),
    comments.map((c) => ({ id: `comment:${c.id}`, kind: "comment" as const, by: c.user, visitId: c.visit.id, visitOwnerId: userId, placeName: c.visit.customName ?? undefined, text: c.text, createdAt: c.createdAt })),
    replies.map((c) => ({ id: `reply:${c.id}`, kind: "reply" as const, by: c.user, visitId: c.visit.id, visitOwnerId: c.visit.userId, placeName: c.visit.customName ?? undefined, text: c.text, createdAt: c.createdAt })),
    requests.map((f) => ({ id: `request:${f.id}`, kind: "request" as const, by: f.requester, createdAt: f.createdAt })),
    asks.map((f) => ({ id: `follow:${f.followerId}`, kind: "followRequest" as const, by: f.follower, createdAt: f.createdAt })),
    notes.flatMap((n) => {
      const by = extra.get(n.byId);
      return by ? [{ id: `note:${n.id}`, kind: n.kind as ActivityKind, by, createdAt: n.createdAt }] : [];
    }),
    outings.flatMap((o) => {
      const by = extra.get(o.invitedById!);
      return by ? [{ id: `outing:${o.outingId}`, kind: "outing" as const, by, placeName: placeNameOf(o.outing.place), createdAt: o.createdAt }] : [];
    }),
    added.map((a) => ({ id: `added:${a.outingId}:${a.by.id}`, kind: "addedTo" as const, by: a.by, outingId: a.outingId, placeName: a.placeName, createdAt: a.createdAt })),
    led.map((l) => ({ id: `because:${l.friendId}:${l.spot}`, kind: "because" as const, by: l.friend, visitId: l.visitId, visitOwnerId: l.friendId, placeName: l.visit.customName ?? undefined, createdAt: l.toldAt! })),
  ];
  const byIds = [...new Set(lists.flat().map((i) => i.by.id))];
  const banned = new Set((await prisma.user.findMany({ where: { id: { in: byIds }, bannedAt: { not: null } }, select: { id: true } })).map((u) => u.id));
  const items = mergeActivity(lists, blocked, banned);
  // A reply on the visit of somebody you only follow: its id would say which day (lib/mask.ts).
  const isFollow = (i: Item) => i.kind === "followed" || i.kind === "followYes";
  const rel = await relations(userId, [...new Set(items.flatMap((i) => (i.visitOwnerId && i.visitOwnerId !== userId ? [i.visitOwnerId] : isFollow(i) ? [i.by.id] : [])))]);
  const idFor = (i: Item) => (i.visitId && i.visitOwnerId && rel.get(i.visitOwnerId)?.friends === false ? mask(i.visitId) : i.visitId);
  const seen = self.activitySeenAt?.getTime() ?? 0;
  res.set("Cache-Control", "private, no-store").json({
    items: items.map(({ by, ...i }) => ({ ...i, visitId: idFor({ by, ...i }), by: person(by), ...(isFollow({ by, ...i }) ? { relation: rel.get(by.id) } : {}) })),
    unseen: before ? 0 : items.filter((i) => i.createdAt.getTime() > seen).length,
    nextBefore: items.length === PAGE ? items[items.length - 1].createdAt : null,
  });
});

/** The spots friends loved after seeing them on yours: how many, and the latest 50. */
peopleRouter.get("/because-of-you", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const [count, rows] = await Promise.all([ledCount(userId), ledList(userId)]);
  res.set("Cache-Control", "private, no-store").json({
    count,
    items: rows.map((l) => ({ friend: person(l.friend), visitId: l.visitId, place: visitPlace(l.visit), verdict: l.visit.verdict, at: l.toldAt })),
  });
});

peopleRouter.post("/activity/seen", requireAuth, async (req, res) => {
  await prisma.user.update({ where: { id: me(req).userId }, data: { activitySeenAt: new Date() } });
  res.status(204).end();
});

// ---------- Mute ----------

/** Mute a friend, or somebody you follow: their visits leave your feed and their alerts stop. They aren't told. */
peopleRouter.put("/friends/:id/mute", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = String(req.params.id);
  if (other === userId || (await relations(userId, [other])).get(other)?.youFollow !== "following") return res.status(404).json({ error: "Not found" });
  await prisma.friendMute.upsert({ where: { userId_mutedId: { userId, mutedId: other } }, create: { userId, mutedId: other }, update: {} });
  res.json({ muted: true });
});

peopleRouter.delete("/friends/:id/mute", requireAuth, async (req, res) => {
  await prisma.friendMute.deleteMany({ where: { userId: me(req).userId, mutedId: String(req.params.id) } });
  res.json({ muted: false });
});

// ---------- @usernames ----------

const searchTries = slidingWindow(120, 3_600_000, "people.searchTries");
const checkTries = slidingWindow(120, 3_600_000, "people.checkTries");

/** Is this username free? {ok} or {ok: false, error}. Yours counts as free. */
peopleRouter.get("/username/check", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!checkTries.take(userId)) return res.status(429).json(TOO_MANY);
  const raw = String(req.query.u ?? "");
  const why = usernameProblem(raw);
  if (why) return res.json({ ok: false, error: why });
  const self = await prisma.user.findUnique({ where: { id: userId }, select: { username: true, usernameLockedAt: true } });
  const mine = self?.usernameLockedAt ? self.username : null;
  // ask=1: they're set, and looking for one to ask for instead (below).
  if (mine && mine !== cleanUsername(raw) && req.query.ask !== "1") return res.json({ ok: false, error: "Your username is set for good.", code: "usernameLocked" });
  res.json((await usernameTaken(cleanUsername(raw), userId)) ? { ok: false, error: "That username is taken. Try another." } : { ok: true, username: cleanUsername(raw) });
});

/** One free username to offer in setup, from your own name: {username} or {username: null}. Saves nothing. */
peopleRouter.get("/username/suggest", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!checkTries.take(userId)) return res.status(429).json(TOO_MANY);
  const self = await prisma.user.findUnique({ where: { id: userId }, select: { username: true, displayName: true, email: true } });
  if (self?.username) return res.json({ username: self.username });
  const ideas = usernameIdeas(self?.displayName, self?.email);
  const [users, held] = await Promise.all([
    prisma.user.findMany({ where: { username: { in: ideas } }, select: { username: true } }),
    prisma.usernameRequest.findMany({ where: { oldUsername: { in: ideas }, status: "approved", userId: { not: userId } }, select: { oldUsername: true } }),
  ]);
  const taken = new Set([...users.map((u) => u.username), ...held.map((h) => h.oldUsername)]);
  res.json({ username: ideas.find((u) => !taken.has(u)) ?? null });
});

// ---------- Changing a set username: you ask, an editor says yes or no ----------

const askTries = slidingWindow(5, 24 * 3_600_000, "people.usernameAsks");
const isDuplicate = (e: unknown) => e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002";

/** Your latest ask: {request: {username, status, createdAt} | null}. */
peopleRouter.get("/me/username-request", requireAuth, async (req, res) => {
  const r = await prisma.usernameRequest.findFirst({ where: { userId: me(req).userId }, orderBy: { createdAt: "desc" }, select: { username: true, status: true, createdAt: true } });
  res.set("Cache-Control", "private, no-store").json({ request: r });
});

/** Ask for a different one: {username, reason?}. Only once yours is set; asking again replaces the open ask. */
peopleRouter.post("/me/username-request", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const username = cleanUsername(String(req.body?.username ?? "")), reason = String(req.body?.reason ?? "").trim().slice(0, 300) || null;
  const why = usernameProblem(username);
  if (why) return res.status(400).json({ error: why, code: why.includes("taken") ? "taken" : "refused" });
  if (reason && isObjectionable(reason)) return res.status(400).json({ error: "Please reword your reason.", code: "reason" });
  const self = await prisma.user.findUnique({ where: { id: userId }, select: { username: true, usernameLockedAt: true } });
  if (!self?.username || !self.usernameLockedAt) return res.status(409).json({ error: "Your username isn't final yet, so you can change it yourself.", code: "notLocked" });
  if (self.username === username) return res.status(400).json({ error: "That's the one you have.", code: "same" });
  if (await usernameTaken(username, userId)) return res.status(409).json({ error: "That username is taken. Try another.", code: "taken" });
  if (!askTries.take(userId)) return res.status(429).json(TOO_MANY);
  const data = { oldUsername: self.username, username, reason, createdAt: new Date() };
  const again = await prisma.usernameRequest.updateMany({ where: { userId, status: "open" }, data });
  try {
    if (again.count === 0) await prisma.usernameRequest.create({ data: { ...data, userId } });
  } catch (e) {
    if (!isDuplicate(e)) throw e;   // a double tap already sent it
  }
  void tellEditors(data);
  res.json({ request: { username, status: "open", createdAt: data.createdAt } });
});

/** Admin: open asks, oldest first. `free`: whether the name can still be given. */
peopleRouter.get("/admin/username-requests", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  const open = await prisma.usernameRequest.findMany({ where: { status: "open" }, orderBy: { createdAt: "asc" }, take: 100, include: { user: { select: { displayName: true, username: true } } } });
  res.set("Cache-Control", "private, no-store").json({
    requests: await Promise.all(open.map(async (r) => ({
      id: r.id, name: r.user.displayName ?? "Someone", from: r.user.username ?? r.oldUsername, to: r.username, reason: r.reason, createdAt: r.createdAt,
      free: !(await usernameTaken(r.username, r.userId)),
    }))),
  });
});

/** Admin: yes. They get the new name, still locked; the old one stays held for them. */
peopleRouter.post("/admin/username-requests/:id/approve", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const r = await prisma.usernameRequest.findFirst({ where: { id: req.params.id, status: "open" }, include: { user: { select: { username: true, friendCode: true, inviteCode: true } } } });
  if (!r) return res.status(404).json({ error: "That one's been answered already." });
  // The app sends the name that was on your screen: if they've asked for another since, look again first.
  if (typeof req.body?.username === "string" && req.body.username !== r.username) return res.status(409).json({ error: "They've just changed what they asked for. Refresh and look again." });
  const grant = foundingGrant(r.user);
  if (grant?.byUsername) return res.status(409).json({ error: "They're a founding creator, listed by this username. Change the list first, or they'd lose their card." });
  if (await usernameTaken(r.username, r.userId)) return res.status(409).json({ error: `@${r.username} has been taken since they asked.` });
  try {
    await prisma.$transaction(async (tx) => {
      // Matched on the name too: they could ask for another one at this very moment.
      const n = await tx.usernameRequest.updateMany({ where: { id: r.id, status: "open", username: r.username }, data: { status: "approved", decidedAt: new Date(), oldUsername: r.user.username ?? r.oldUsername } });
      if (n.count === 0) throw new Error("answered");
      await tx.user.update({ where: { id: r.userId }, data: { username: r.username, usernameLockedAt: new Date() } });
    });
  } catch (e) {
    if (isDuplicate(e)) return res.status(409).json({ error: `@${r.username} has been taken since they asked.` });
    if (e instanceof Error && e.message === "answered") return res.status(409).json({ error: "They've just changed what they asked for. Refresh and look again." });
    throw e;
  }
  void pushToUser(r.userId, (l) => pushText.usernameChanged(r.username, l), { thread: "account", kind: "username", collapseId: "username", anyPhone: true });
  res.json({ ok: true });
});

/** Admin: no. They keep the one they have. */
peopleRouter.post("/admin/username-requests/:id/decline", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const n = await prisma.usernameRequest.updateMany({ where: { id: req.params.id, status: "open" }, data: { status: "declined", decidedAt: new Date() } });
  if (n.count === 0) return res.status(404).json({ error: "That one's been answered already." });
  res.json({ ok: true });
});

/** Rank: exact username, then username starts with it, then name matches. Pure, for tests. */
export function rankPeople<T extends { username: string | null; displayName: string | null }>(q: string, people: T[]): T[] {
  const score = (p: T) => (p.username === q ? 0 : p.username?.startsWith(q) ? 1 : 2);
  return [...people].sort((a, b) => score(a) - score(b) || (a.username ?? "").localeCompare(b.username ?? ""));
}

/**
 * GET /people/search?q=: people who've picked a username, by @username or name. Never you, anyone blocked either
 * way, or banned accounts. Each comes with where you stand: friend, requested, incoming or none.
 */
peopleRouter.get("/people/search", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!searchTries.take(userId)) return res.status(429).json(TOO_MANY);
  const raw = String(req.query.q ?? "").trim().slice(0, 40);
  const q = cleanUsername(raw);
  if (q.length < 2 || me(req).banned) return res.json({ people: [] });
  const blocked = await blockedIds(userId);
  const found = await prisma.user.findMany({
    where: {
      username: { not: null }, bannedAt: null, id: { notIn: [userId, ...blocked] },
      OR: [{ username: { startsWith: q } }, { displayName: { contains: raw.replace(/^@/, ""), mode: "insensitive" } }],
    },
    select: { ...userSelect, account: true }, take: 40,
  });
  const ranked = rankPeople(q, found).slice(0, 20);
  const ids = ranked.map((u) => u.id);
  const links = ids.length ? await prisma.friendship.findMany({
    where: { OR: [{ requesterId: userId, addresseeId: { in: ids } }, { addresseeId: userId, requesterId: { in: ids } }] },
    select: { requesterId: true, addresseeId: true, status: true },
  }) : [];
  const rel = await relations(userId, ids);
  res.set("Cache-Control", "private, no-store").json({
    people: ranked.map((u) => {
      const l = links.find((x) => x.requesterId === u.id || x.addresseeId === u.id);
      const status = !l ? "none" : l.status === "accepted" ? "friend" : l.requesterId === userId ? "requested" : "incoming";
      return { ...person(u), status, account: asAccount(u.account), relation: rel.get(u.id) };
    }),
  });
});

// ---------- No. 0001 ----------

/** Admin: who holds No. 0001 now, so the founder can see before taking it. */
peopleRouter.get("/admin/founder", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can see this." });
  const userId = me(req).userId;
  const [holder, mine] = await Promise.all([
    prisma.user.findUnique({ where: { memberNo: 1 }, select: { id: true, displayName: true, createdAt: true, _count: { select: { visitEntries: true } } } }),
    prisma.user.findUnique({ where: { id: userId }, select: { memberNo: true, founder: true } }),
  ]);
  res.json({
    yourNo: mine?.memberNo ?? null,
    founder: mine?.founder ?? false,
    holder: holder ? { you: holder.id === userId, name: holder.displayName, memberSince: holder.createdAt, visits: holder._count.visitEntries } : null,
  });
});

/**
 * Admin: become Chili's founder. You take No. 0001 (whoever had it gets your old number) and every invite reward.
 * Only one founder at a time.
 */
peopleRouter.post("/admin/founder", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can do this." });
  const userId = me(req).userId;
  const mine = await prisma.user.findUnique({ where: { id: userId }, select: { memberNo: true } });
  if (!mine) return res.status(401).json({ error: "Account not found." });
  const holder = await prisma.user.findUnique({ where: { memberNo: 1 }, select: { id: true } });
  const before = await prisma.user.findMany({ where: { founder: true, id: { not: userId } }, select: { id: true } });
  await prisma.$transaction([
    prisma.user.updateMany({ where: { founder: true, id: { not: userId } }, data: { founder: false } }),
    ...(holder && holder.id !== userId
      ? [
          prisma.user.update({ where: { id: holder.id }, data: { memberNo: -1 } }),
          prisma.user.update({ where: { id: userId }, data: { memberNo: 1, founder: true } }),
          prisma.user.update({ where: { id: holder.id }, data: { memberNo: mine.memberNo } }),
        ]
      : [prisma.user.update({ where: { id: userId }, data: { memberNo: 1, founder: true } })]),
  ]);
  // Pro for good goes with being the founder, so it leaves whoever was before.
  for (const id of [userId, ...before.map((u) => u.id)]) await refreshPro(id);
  res.json({ memberNo: 1, founder: true });
});
