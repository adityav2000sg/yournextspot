import { Router, type Request } from "express";
import type { Prisma } from "@prisma/client";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { rememberPlace } from "../lib/linkPlaces.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { pushToUser } from "../lib/push.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { firstOf, pushText, yourSpot, type Lang } from "../lib/pushText.js";
import { dayWords, isDay, pairKey, placeNameOf, removeMessage, waitingFor } from "../lib/chats.js";

/**
 * Chats about places. Mounted under /native.
 *
 * Two people who are friends, and nobody else: no strangers, no requests, at any age. A chat starts from words or a place,
 * and a place keeps its state (who wants to go, the day they picked). When the friendship ends or either one blocks the
 * other, the chat is out of sight for both, and comes back only if they're friends again. Everything written goes
 * through the word filter; any message can be reported (POST /reports with messageId) or taken back by its writer.
 *
 * GET    /chats                              every chat with something in it, newest first, and who can get one
 * GET    /chats/with/:friendId?rev=&before=  one chat, newest 50 messages; {same:true} when nothing changed since rev
 * POST   /chats/with/:friendId/places        {id, placeKey, place, link?, text?, want?}
 * POST   /chats/with/:friendId/messages      {id, text, replyTo?}
 * POST   /chats/with/:friendId/read          {upTo?} the newest message on screen
 * POST   /chats/with/:friendId/typing
 * GET    /chats/with/:friendId/search?q=     up to 50 messages with those words, newest first
 * PUT    /chats/settings                     {receipts}
 * PUT    /chats/places/:cardId/want          {want}
 * PUT    /chats/places/:cardId/day           {day, time?} (day null takes it off)
 * PUT    /chats/messages/:id                 {text} change your own words, for 15 minutes
 * PUT    /chats/messages/:id/reaction        {kind} heart, yes, ha or spicy; null takes it off
 * DELETE /chats/messages/:id                 unsend, for both
 */
export const chatsRouter = Router();

/**
 * No chats where the app says its App Store is one of env.chatsClosedIn. Asking for the list from there takes this person's
 * chats away: friends then see that they can't get one, and send a link. What was said stays, for if they move back.
 */
chatsRouter.use("/chats", requireAuth, async (req, res, next) => {
  if (!env.chatsClosedIn.includes(String(req.get("x-store-country") ?? "").toUpperCase())) return next();
  await prisma.user.updateMany({ where: { id: me(req).userId, chatsAt: { not: null } }, data: { chatsAt: null } });
  if (req.method === "GET" && req.path === "/") return res.set("Cache-Control", "private, no-store").json({ closed: true, receipts: true, chats: [], canChat: [] });
  res.status(403).json(CLOSED);
});
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

const dayTries = slidingWindow(500, 24 * 3_600_000, "chats.day");
const burstTries = slidingWindow(30, 60_000, "chats.burst");
const typingTries = slidingWindow(40, 60_000);
const searchTries = slidingWindow(60, 60_000);
const PAGE = 50;
const EDIT_MS = 15 * 60_000;
const REACTIONS = ["heart", "yes", "ha", "spicy"] as const;

/** Who's typing to whom, for a few seconds. Memory only: losing it in a restart costs nothing. */
const typing = new Map<string, number>();
const TYPING_MS = 7_000;
const typingKey = (from: string, to: string) => `${from}>${to}`;
const isTyping = (from: string, to: string) => {
  const at = typing.get(typingKey(from, to));
  if (at && Date.now() - at < TYPING_MS) return true;
  if (at) typing.delete(typingKey(from, to));
  return false;
};

const NOT_FRIENDS = { error: "You two need to be friends on Chili to chat." };
const NOT_NOW = { error: "Your account can't send messages right now. Write to Chili support if you think this is a mistake." };
const CLOSED = { error: "Chats aren't open in your country yet." };
const OLD_APP = { error: "They can't get chats yet. Send it as a link for now.", code: "old-app" };
const GONE = { error: "That message isn't there any more." };
const NOT_THERE = { error: "That place isn't in your chat any more." };

const friendWhere = (userId: string) => ({ status: "accepted" as const, OR: [{ requesterId: userId }, { addresseeId: userId }] });
const face = { id: true, displayName: true, avatarAt: true } as const;
const person = (u: { id: string; displayName: string | null; avatarAt: Date | null }) =>
  ({ id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null });

/** The friend, when the two may chat: friends, neither blocked, and still allowed on Chili. */
async function friendOf(userId: string, otherId: string) {
  if (userId === otherId) return null;
  const [ship, blocked] = await Promise.all([
    prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: userId, addresseeId: otherId }, { requesterId: otherId, addresseeId: userId }] },
      select: { id: true },
    }),
    blockedIds(userId),
  ]);
  if (!ship || blocked.has(otherId)) return null;
  return prisma.user.findFirst({ where: { id: otherId, bannedAt: null }, select: { ...face, chatsAt: true, chatReceipts: true } });
}

const cardInclude = { wants: { select: { userId: true }, orderBy: { at: "asc" } } } satisfies Prisma.ChatPlaceInclude;
const showCard = (c: Prisma.ChatPlaceGetPayload<{ include: typeof cardInclude }>) =>
  ({ id: c.id, placeKey: c.placeKey, place: c.place, link: c.link, day: c.day, time: c.time, wants: c.wants.map((w) => w.userId) });
type Shown = { id: string; userId: string; kind: string; text: string | null; cardId: string | null; replyTo?: string | null; editedAt?: Date | null; createdAt: Date; reactions?: { userId: string; kind: string }[] };
const showMessage = (m: Shown, viewer: string) => ({
  id: m.id, by: m.userId, mine: m.userId === viewer, kind: m.kind, text: m.text, cardId: m.cardId, createdAt: m.createdAt,
  replyTo: m.replyTo ?? null, edited: !!m.editedAt,
  reactions: (m.reactions ?? []).map((r) => ({ by: r.userId, mine: r.userId === viewer, kind: r.kind })),
});
const withReactions = { reactions: { select: { userId: true, kind: true }, orderBy: { at: "asc" } } } satisfies Prisma.ChatMessageInclude;

/** Everything that stops someone sending, in the order they'd want to hear it. Null: go ahead. */
async function refusal(userId: string, words: (string | null | undefined)[]): Promise<{ status: number; body: object } | null> {
  if (words.some((w) => w && isObjectionable(w))) return { status: 400, body: BLOCKED };
  if (!burstTries.take(userId) || !dayTries.take(userId)) return { status: 429, body: TOO_MANY };
  const u = await prisma.user.findUnique({ where: { id: userId }, select: { bannedAt: true } });
  return !u || u.bannedAt ? { status: 403, body: NOT_NOW } : null;
}

/** The pair's room with its row held, so two sends at once can't make two, and `rev` goes up by one each time. */
async function touch(tx: Prisma.TransactionClient, a: string, b: string, make: boolean) {
  const key = pairKey(a, b);
  if (make) {
    // createMany with skipDuplicates: two phones starting the same chat at once both find the one room.
    await tx.chatRoom.createMany({ data: [{ pairKey: key }], skipDuplicates: true });
  }
  const now = new Date();
  const moved = await tx.chatRoom.updateMany({ where: { pairKey: key }, data: { rev: { increment: 1 }, lastAt: now } });
  if (!moved.count) return null;
  const room = await tx.chatRoom.findUniqueOrThrow({ where: { pairKey: key } });
  if (make) await tx.chatSeat.createMany({ data: [a, b].map((userId) => ({ roomId: room.id, userId })), skipDuplicates: true });
  return room;
}

const clientId = z.string().trim().min(8).max(64).regex(/^[A-Za-z0-9-]+$/);
const words = z.string().trim().min(1).max(1000);

/** A phone sending the same message again after bad signal: the first one stands. Someone else's id is refused. */
async function already(id: string, userId: string, db: Prisma.TransactionClient = prisma) {
  return db.chatMessage.findUnique({ where: { id }, include: withReactions })
    .then((m) => (m ? (m.userId === userId ? m : "taken" as const) : null));
}

chatsRouter.get("/chats", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.user.updateMany({ where: { id: userId, chatsAt: null }, data: { chatsAt: new Date() } });
  const [ships, blocked] = await Promise.all([
    prisma.friendship.findMany({ where: friendWhere(userId), select: { requesterId: true, addresseeId: true } }),
    blockedIds(userId),
  ]);
  const mine = await prisma.user.findUnique({ where: { id: userId }, select: { chatReceipts: true } });
  const ids = ships.map((s) => (s.requesterId === userId ? s.addresseeId : s.requesterId)).filter((id) => !blocked.has(id));
  const [friends, rooms] = await Promise.all([
    prisma.user.findMany({ where: { id: { in: ids }, bannedAt: null }, select: { ...face, chatsAt: true } }),
    prisma.chatRoom.findMany({
      where: { pairKey: { in: ids.map((id) => pairKey(userId, id)) } },
      orderBy: { lastAt: "desc" },
      include: {
        seats: true,
        messages: { orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 1, include: { card: { select: { place: true } } } },
      },
    }),
  ]);
  const unread = await Promise.all(rooms.map((r) => {
    const readAt = r.seats.find((s) => s.userId === userId)?.readAt;
    return prisma.chatMessage.count({ where: { roomId: r.id, userId: { not: userId }, ...(readAt ? { createdAt: { gt: readAt } } : {}) } });
  }));
  await arrived(userId, rooms.flatMap((r) => (r.messages[0] ? [{ id: r.id, at: r.messages[0].createdAt, had: r.seats.find((s) => s.userId === userId)?.gotAt ?? null }] : [])));
  res.set("Cache-Control", "private, no-store").json({
    receipts: mine?.chatReceipts ?? true,
    chats: rooms.flatMap((r, i) => {
      const friend = friends.find((f) => r.pairKey === pairKey(userId, f.id)), last = r.messages[0];
      if (!friend || !last) return [];
      return [{ friend: person(friend), rev: r.rev, unread: unread[i], last: { ...showMessage(last, userId), placeName: placeNameOf(last.card?.place) || null } }];
    }),
    // Friends whose app can show a chat. Everyone else gets the place as a link.
    canChat: friends.filter((f) => f.chatsAt).map((f) => f.id),
  });
});

/** These have reached this person's phone. Only written when there's something newer, so asking again costs nothing. */
async function arrived(userId: string, rooms: { id: string; at: Date; had: Date | null }[]) {
  await Promise.all(rooms.filter((r) => !r.had || r.had < r.at).map((r) =>
    prisma.chatSeat.updateMany({ where: { roomId: r.id, userId }, data: { gotAt: r.at } })));
}

chatsRouter.put("/chats/settings", requireAuth, async (req, res) => {
  const body = z.object({ receipts: z.boolean() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That didn't work. Try again." });
  await prisma.user.update({ where: { id: me(req).userId }, data: { chatReceipts: body.data.receipts } });
  res.json({ receipts: body.data.receipts });
});

chatsRouter.get("/chats/with/:friendId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const friend = await friendOf(userId, req.params.friendId);
  if (!friend) return res.status(404).json(NOT_FRIENDS);
  res.set("Cache-Control", "private, no-store");
  const [room, mine] = await Promise.all([
    prisma.chatRoom.findUnique({ where: { pairKey: pairKey(userId, friend.id) }, include: { seats: true, messages: { orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 1, select: { createdAt: true } } } }),
    prisma.user.findUnique({ where: { id: userId }, select: { chatReceipts: true } }),
  ]);
  const theirs = room?.seats.find((s) => s.userId === friend.id);
  // How far they've got with what you said. Read is only told when both of you share it.
  const theySaw = {
    typing: isTyping(friend.id, userId), got: theirs?.gotAt ?? null,
    read: mine?.chatReceipts && friend.chatReceipts ? theirs?.readAt ?? null : null,
  };
  const head = { friend: person(friend), canChat: !!friend.chatsAt, ...theySaw };
  if (room?.messages[0]) await arrived(userId, [{ id: room.id, at: room.messages[0].createdAt, had: room.seats.find((s) => s.userId === userId)?.gotAt ?? null }]);
  if (!room) return res.json({ ...head, rev: 0, messages: [], places: [], more: false });
  if (req.query.rev !== undefined && Number(req.query.rev) === room.rev) return res.json({ same: true, rev: room.rev, ...theySaw });
  // Older ones: pass the oldest message you have as ?before=.
  const before = typeof req.query.before === "string"
    ? await prisma.chatMessage.findFirst({ where: { id: req.query.before, roomId: room.id }, select: { id: true, createdAt: true } }) : null;
  const rows = await prisma.chatMessage.findMany({
    where: { roomId: room.id, ...(before ? { OR: [{ createdAt: { lt: before.createdAt } }, { createdAt: before.createdAt, id: { lt: before.id } }] } : {}) },
    orderBy: [{ createdAt: "desc" }, { id: "desc" }],
    take: PAGE + 1,
    include: withReactions,
  });
  const page = rows.slice(0, PAGE).reverse();
  const cards = await prisma.chatPlace.findMany({
    where: { id: { in: page.flatMap((m) => (m.cardId ? [m.cardId] : [])) } }, include: cardInclude, orderBy: { createdAt: "asc" },
  });
  res.json({ ...head, rev: room.rev, messages: page.map((m) => showMessage(m, userId)), places: cards.map(showCard), more: rows.length > PAGE });
});

const placeBody = z.object({
  id: clientId,
  placeKey: z.string().trim().min(1).max(200),
  place: z.object({ name: z.string().trim().min(1).max(200) }).passthrough()
    .refine((p) => JSON.stringify(p).length <= 4_000),
  link: z.string().trim().max(1000).url().refine((u) => u.startsWith("https://")).optional(),
  /** Said with it, as the next message. */
  text: words.optional(),
  /** False when they've been already and are only recommending it. */
  want: z.boolean().default(true),
});

chatsRouter.post("/chats/with/:friendId/places", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = placeBody.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  const b = body.data;
  const friend = await friendOf(userId, req.params.friendId);
  if (!friend) return res.status(404).json(NOT_FRIENDS);
  if (!friend.chatsAt) return res.status(409).json(OLD_APP);
  const was = await already(b.id, userId);
  if (was === "taken") return res.status(400).json({ error: "Which place?" });
  if (was) return res.json({ message: showMessage(was, userId) });
  const no = await refusal(userId, [b.text, b.place.name]);
  if (no) return res.status(no.status).json(no.body);
  const today = new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);
  const out = await prisma.$transaction(async (tx) => {
    const room = (await touch(tx, userId, friend.id, true))!;
    // Asked again now the room is held: both copies of a doubled send can have passed the first look.
    const first = await already(b.id, userId, tx);
    if (first && first !== "taken" && first.cardId) return { m: first, room, again: true, card: await tx.chatPlace.findUniqueOrThrow({ where: { id: first.cardId }, include: cardInclude }) };
    // The same place again is the same card, unless they've already been: then it's a new night.
    const had = await tx.chatPlace.findFirst({
      where: { roomId: room.id, placeKey: b.placeKey, OR: [{ day: null }, { day: { gte: today } }] }, orderBy: { createdAt: "desc" },
    });
    const card = had
      ? await tx.chatPlace.update({ where: { id: had.id }, data: { place: b.place as Prisma.InputJsonValue, ...(b.link ? { link: b.link } : {}) } })
      : await tx.chatPlace.create({ data: { roomId: room.id, placeKey: b.placeKey, place: b.place as Prisma.InputJsonValue, link: b.link ?? null } });
    if (b.want) await tx.chatWant.createMany({ data: [{ cardId: card.id, userId }], skipDuplicates: true });
    const at = Date.now();
    const m = await tx.chatMessage.create({ data: { id: b.id, roomId: room.id, userId, kind: "place", cardId: card.id, createdAt: new Date(at) } });
    if (b.text) await tx.chatMessage.create({ data: { id: `${b.id}-t`, roomId: room.id, userId, kind: "text", text: b.text, createdAt: new Date(at + 1) } });
    return { m, room, again: false, card: await tx.chatPlace.findUniqueOrThrow({ where: { id: card.id }, include: cardInclude }) };
  });
  res.status(201).json({ message: showMessage(out.m, userId), place: showCard(out.card), rev: out.room.rev });
  // Which place that Reel is about: the next person to share it has it filled in.
  if (b.link && !out.again) void rememberPlace(userId, b.link, { ...b.place, key: b.placeKey }).catch(() => {});
  if (!out.again) void tell(userId, friend.id, out.room.id, out.m.id, (who, l) => {
    const a = pushText.chatPlace(who, placeNameOf(b.place) || yourSpot[l], l);
    return b.text ? { ...a, body: quote(b.text) } : a;
  });
});

chatsRouter.post("/chats/with/:friendId/messages", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ id: clientId, text: words, replyTo: z.string().max(80).optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Messages are 1 to 1,000 characters." });
  const { id, text, replyTo } = body.data;
  const friend = await friendOf(userId, req.params.friendId);
  if (!friend) return res.status(404).json(NOT_FRIENDS);
  if (!friend.chatsAt) return res.status(409).json(OLD_APP);
  const was = await already(id, userId);
  if (was === "taken") return res.status(400).json({ error: "Messages are 1 to 1,000 characters." });
  if (was) return res.json({ message: showMessage(was, userId) });
  const no = await refusal(userId, [text]);
  if (no) return res.status(no.status).json(no.body);
  const out = await prisma.$transaction(async (tx) => {
    const room = (await touch(tx, userId, friend.id, true))!;
    const first = await already(id, userId, tx);
    if (first && first !== "taken") return { room, m: first, again: true };
    // Only an answer to something in this chat. One that's just been taken back: the words still go.
    const to = replyTo ? await tx.chatMessage.findFirst({ where: { id: replyTo, roomId: room.id }, select: { id: true } }) : null;
    return { room, again: false, m: await tx.chatMessage.create({ data: { id, roomId: room.id, userId, kind: "text", text, replyTo: to?.id ?? null }, include: withReactions }) };
  });
  typing.delete(typingKey(userId, friend.id));
  res.status(201).json({ message: showMessage(out.m, userId), rev: out.room.rev });
  if (!out.again) void tell(userId, friend.id, out.room.id, out.m.id, (who) => ({ title: who, body: quote(text) }));
});

chatsRouter.post("/chats/with/:friendId/read", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Up to the newest message on screen, so one that lands in the same second is still unread. Older apps don't say which.
  const room = { pairKey: pairKey(userId, req.params.friendId) };
  const upTo = z.object({ upTo: z.string().max(80) }).safeParse(req.body);
  const seen = upTo.success ? await prisma.chatMessage.findFirst({ where: { id: upTo.data.upTo, room }, select: { createdAt: true } }) : null;
  if (upTo.success && !seen) return res.status(204).end();
  const readAt = seen?.createdAt ?? new Date();
  await prisma.chatSeat.updateMany({ where: { userId, room, OR: [{ readAt: null }, { readAt: { lt: readAt } }] }, data: { readAt } });
  res.status(204).end();
});

chatsRouter.post("/chats/with/:friendId/typing", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Said and forgotten: no answer worth waiting for, and only a friend's phone ever asks.
  if (typingTries.take(userId)) {
    if (typing.size > 5_000) typing.clear();
    typing.set(typingKey(userId, req.params.friendId), Date.now());
  }
  res.status(204).end();
});

chatsRouter.get("/chats/with/:friendId/search", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const q = z.string().trim().min(2).max(80).safeParse(req.query.q);
  if (!q.success) return res.json({ messages: [] });
  if (!searchTries.take(userId)) return res.status(429).json(TOO_MANY);
  const friend = await friendOf(userId, req.params.friendId);
  if (!friend) return res.status(404).json(NOT_FRIENDS);
  const has = q.data.replace(/[\\%_]/g, "\\$&");
  const rows = await prisma.chatMessage.findMany({
    where: { room: { pairKey: pairKey(userId, friend.id) }, kind: "text", text: { contains: has, mode: "insensitive" } },
    orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 50, include: withReactions,
  });
  res.set("Cache-Control", "private, no-store").json({ messages: rows.map((m) => showMessage(m, userId)) });
});

/** A message in a chat this person can see now, and who the friend is. */
async function messageFor(userId: string, id: string) {
  const m = await prisma.chatMessage.findFirst({ where: { id, room: { seats: { some: { userId } } } }, include: { room: { include: { seats: true } } } });
  const other = m?.room.seats.find((s) => s.userId !== userId)?.userId;
  const friend = other ? await friendOf(userId, other) : null;
  return m && friend ? { m, friend } : null;
}

chatsRouter.put("/chats/messages/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ text: words }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Messages are 1 to 1,000 characters." });
  const at = await messageFor(userId, req.params.id);
  if (!at) return res.status(404).json(GONE);
  if (at.m.userId !== userId || at.m.kind !== "text") return res.status(403).json({ error: "Only the person who wrote it can edit it." });
  if (Date.now() - at.m.createdAt.getTime() > EDIT_MS) return res.status(409).json({ error: "You can edit a message for 15 minutes.", code: "too-late" });
  const no = await refusal(userId, [body.data.text]);
  if (no) return res.status(no.status).json(no.body);
  const m = await prisma.$transaction(async (tx) => {
    await touchOnly(tx, at.m.roomId);
    if (!(await tx.chatMessage.updateMany({ where: { id: at.m.id }, data: { text: body.data.text, ...(body.data.text !== at.m.text ? { editedAt: new Date() } : {}) } })).count) return null;
    return tx.chatMessage.findUnique({ where: { id: at.m.id }, include: withReactions });
  });
  if (!m) return res.status(404).json(GONE);
  res.json({ message: showMessage(m, userId) });
});

chatsRouter.put("/chats/messages/:id/reaction", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ kind: z.enum(REACTIONS).nullable() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That didn't work. Try again." });
  const at = await messageFor(userId, req.params.id);
  if (!at) return res.status(404).json(GONE);
  const no = await refusal(userId, []);
  if (no) return res.status(no.status).json(no.body);
  const kind = body.data.kind;
  const m = await prisma.$transaction(async (tx) => {
    await touchOnly(tx, at.m.roomId);
    if (!(await tx.chatMessage.count({ where: { id: at.m.id } }))) return null;
    if (kind) await tx.chatReaction.upsert({ where: { messageId_userId: { messageId: at.m.id, userId } }, create: { messageId: at.m.id, userId, kind }, update: { kind } });
    else await tx.chatReaction.deleteMany({ where: { messageId: at.m.id, userId } });
    return tx.chatMessage.findUnique({ where: { id: at.m.id }, include: withReactions });
  });
  if (!m) return res.status(404).json(GONE);
  res.json({ message: showMessage(m, userId) });
});

/** Something in the room changed without anything new being said: open chats fetch it, and it doesn't move up the list. */
const touchOnly = (tx: Prisma.TransactionClient, roomId: string) => tx.chatRoom.updateMany({ where: { id: roomId }, data: { rev: { increment: 1 } } });

/** The card, if it's in a chat this person can see now, and who the friend is. */
async function cardFor(userId: string, cardId: string) {
  const card = await prisma.chatPlace.findFirst({ where: { id: cardId, room: { seats: { some: { userId } } } }, include: { room: { include: { seats: true } } } });
  const other = card?.room.seats.find((s) => s.userId !== userId)?.userId;
  const friend = other ? await friendOf(userId, other) : null;
  return card && friend ? { card, friend } : null;
}

chatsRouter.put("/chats/places/:cardId/want", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ want: z.boolean() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  const at = await cardFor(userId, req.params.cardId);
  if (!at) return res.status(404).json(NOT_THERE);
  const no = await refusal(userId, []);
  if (no) return res.status(no.status).json(no.body);
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, at.friend.id, false);
    if (!room || !(await tx.chatPlace.count({ where: { id: at.card.id } }))) return null;
    let isNew = false;
    if (body.data.want) isNew = (await tx.chatWant.createMany({ data: [{ cardId: at.card.id, userId }], skipDuplicates: true })).count > 0;
    else {
      await tx.chatWant.deleteMany({ where: { cardId: at.card.id, userId } });
      await tx.chatMessage.deleteMany({ where: { cardId: at.card.id, userId, kind: "want" } });
    }
    if (isNew) await tx.chatMessage.create({ data: { id: `want-${at.card.id}-${userId}-${room.rev}`, roomId: room.id, userId, kind: "want", cardId: at.card.id } });
    const card = await tx.chatPlace.findUniqueOrThrow({ where: { id: at.card.id }, include: cardInclude });
    return { room, card, isNew };
  });
  if (!out) return res.status(404).json(NOT_THERE);
  res.json({ place: showCard(out.card), rev: out.room.rev });
  if (out.isNew && out.card.wants.length > 1) void tell(userId, at.friend.id, out.room.id, `want-${out.card.id}`, (who, l) => pushText.chatBoth(who, placeNameOf(out.card.place) || yourSpot[l], l));
});

chatsRouter.put("/chats/places/:cardId/day", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({
    day: z.string().refine(isDay).nullable(),
    time: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/).nullable().optional(),
  }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which day?" });
  const at = await cardFor(userId, req.params.cardId);
  if (!at) return res.status(404).json(NOT_THERE);
  const no = await refusal(userId, []);
  if (no) return res.status(no.status).json(no.body);
  const day = body.data.day, time = day ? body.data.time ?? null : null;
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, at.friend.id, false);
    const now = room && await tx.chatPlace.findUnique({ where: { id: at.card.id } });
    if (!room || !now) return null;
    const changed = now.day !== day || now.time !== time;
    if (changed) {
      await tx.chatPlace.update({ where: { id: now.id }, data: { day, time } });
      // One line per place for the day: the newest replaces the one before.
      await tx.chatMessage.deleteMany({ where: { cardId: now.id, kind: "day" } });
      if (day) {
        await tx.chatWant.createMany({ data: [{ cardId: now.id, userId }], skipDuplicates: true });
        await tx.chatMessage.create({ data: { id: `day-${now.id}-${room.rev}`, roomId: room.id, userId, kind: "day", cardId: now.id } });
      }
    }
    return { room, changed, card: await tx.chatPlace.findUniqueOrThrow({ where: { id: now.id }, include: cardInclude }) };
  });
  if (!out) return res.status(404).json(NOT_THERE);
  res.json({ place: showCard(out.card), rev: out.room.rev });
  if (out.changed && day) void tell(userId, at.friend.id, out.room.id, `day-${out.card.id}`, (who, l) => pushText.chatDay(who, placeNameOf(out.card.place) || yourSpot[l], dayWords(day, time, l), l));
});

chatsRouter.delete("/chats/messages/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const m = await prisma.chatMessage.findUnique({ where: { id: req.params.id }, select: { userId: true, kind: true } });
  if (!m) return res.status(204).end();
  if (m.userId !== userId || m.kind === "want" || m.kind === "day") return res.status(403).json({ error: "Only the person who wrote it can take it back." });
  await removeMessage(req.params.id);
  res.status(204).end();
});

const quote = (t: string) => (t.length > 160 ? `${t.slice(0, 157)}...` : t);

/**
 * One alert, under the sender's name. A muted friend's never arrives (pushToUser), nor with Messages switched off.
 * Each message is its own alert, stacked by chat on the lock screen, so an earlier one isn't lost under the next.
 */
async function tell(fromId: string, toId: string, roomId: string, messageId: string, alert: (who: string, l: Lang) => { title: string; body: string }) {
  try {
    const [from, badge] = await Promise.all([prisma.user.findUnique({ where: { id: fromId }, select: { displayName: true } }), waitingFor(toId)]);
    await pushToUser(toId, (l) => alert(firstOf(from?.displayName, l), l),
      { thread: `chat-${roomId}`, kind: "chat", collapseId: `chat-${messageId}`, data: { friendId: fromId, messageId }, from: fromId, badge });
  } catch (e) { console.error("chat alert failed", e); }
}
