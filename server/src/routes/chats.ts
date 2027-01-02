import { Router, type Request } from "express";
import type { Prisma } from "@prisma/client";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { rememberPlace } from "../lib/linkPlaces.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { pushToUser } from "../lib/push.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { firstOf, pushText, yourSpot, type Lang } from "../lib/pushText.js";
import { chatsClosed, chatsOff, closedClock } from "../lib/chatDoor.js";
import { dayWords, isDay, stillAhead, leaveCrewChat, pairKey, placeNameOf, removeMessage, waitingFor } from "../lib/chats.js";
import { validTimeZone } from "../lib/archetype.js";

/**
 * Chats. Mounted under /native.
 *
 * One friend, or a crew. `:who` is a friend's id, or "crew:<crew id>".
 *
 * A friend: you're friends and neither has blocked the other. When that ends the chat is out of sight for both, and comes
 * back only if they're friends again.
 *
 * A crew: a link lets people into a crew who don't know each other, so being in one doesn't put you in its chat. You choose
 * to come in, you see what's said from then on, and you can leave or silence it. Two people where one has blocked the other
 * never see a word of each other's in it, nor anyone who's banned. Leaving the crew, or being taken out of it, ends it.
 *
 * Everything written goes through the word filter; any message can be reported (POST /reports with messageId, or crewId for
 * the whole crew) or taken back by its writer. Nobody has chats where they're closed (lib/chatDoor.ts): no reading, no
 * writing, no alerts, no seat in a crew's chat, whatever the others do.
 *
 * GET    /chats                              every chat with something in it, newest first; who can get one; your crews
 * GET    /chats/my-trips/:tripId             what friends added to it
 * POST   /chats/crews/:id/join | /leave      come into a crew's chat, or go
 * PUT    /chats/crews/:id/mute               {muted}
 * GET    /chats/with/:who?rev=&before=       one chat, newest 50 messages; {same:true} when nothing changed since rev
 * POST   /chats/with/:who/places             {id, placeKey, place, link?, text?, want?}
 * POST   /chats/with/:who/messages           {id, text, replyTo?}
 * POST   /chats/with/:who/votes              {id, options: [{placeKey, place}], day?, time?} "Where on Thursday?"
 * POST   /chats/with/:who/trips              {id, tripId, trip}
 * POST   /chats/with/:who/read               {upTo?} the newest message on screen
 * POST   /chats/with/:who/typing
 * GET    /chats/with/:who/search?q=          up to 50 messages with those words, newest first
 * PUT    /chats/settings                     {receipts}
 * PUT    /chats/places/:cardId/want          {want}
 * PUT    /chats/places/:cardId/day           {day, time?} (day null takes it off)
 * PUT    /chats/votes/:id                    {placeKey} your voice; null takes it back
 * POST   /chats/votes/:id/settle             {placeKey?} the winner becomes the plan
 * POST   /chats/trips/:cardId/stops          {placeKey, place, day?}
 * DELETE /chats/trips/:cardId/stops/:key     yours, or any on your own trip
 * PUT    /chats/my-trips/:tripId             {trip | null, tripId?} its owner changed it, or it's off
 * PUT    /chats/messages/:id                 {text} change your own words, for 15 minutes
 * PUT    /chats/messages/:id/reaction        {kind} heart, yes, ha or spicy; null takes it off
 * DELETE /chats/messages/:id                 unsend, for everyone
 */
export const chatsRouter = Router();

/**
 * Closed here (lib/chatDoor.ts). Asking for the list takes this person's chats away: friends then see that they can't get
 * one, and send a link. What was said stays, for when they're somewhere it's open.
 */
chatsRouter.use("/chats", requireAuth, async (req, res, next) => {
  const off = chatsOff();
  if (!off && !(await chatsClosed(req))) return next();
  // Switched off for everyone for a while, they're still somebody who can get chats: all is as it was once it's back on.
  if (!off) await prisma.user.updateMany({ where: { id: me(req).userId, chatsAt: { not: null } }, data: { chatsAt: null } });
  if (req.method === "GET" && req.path === "/") return res.set("Cache-Control", "private, no-store").json({ closed: true, receipts: true, chats: [], crews: [], canChat: [] });
  // Leaving is always possible.
  if (req.method === "POST" && /^\/crews\/[^/]+\/leave$/.test(req.path)) return next();
  res.status(403).json(off ? OFF : CLOSED);
});
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

const dayTries = slidingWindow(500, 24 * 3_600_000, "chats.day");
const burstTries = slidingWindow(30, 60_000, "chats.burst");
const typingTries = slidingWindow(40, 60_000);
const searchTries = slidingWindow(60, 60_000);
const comeTries = slidingWindow(40, 24 * 3_600_000, "chats.come");
/** "Priya started a chat in the crew": once a day at most, however often it's emptied and begun again. */
const startOnce = slidingWindow(1, 24 * 3_600_000, "chats.crewStart");
const PAGE = 50;
const EDIT_MS = 15 * 60_000;
const REACTIONS = ["heart", "yes", "ha", "spicy"] as const;

/** Who's typing to whom, for a few seconds. Memory only: losing it in a restart costs nothing. `to` is a person or "crew:<id>". */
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
const OFF = { error: "Chats are off for now. Try again later." };
const OLD_APP = { error: "They can't get chats yet. Send it as a link for now.", code: "old-app" };
const GONE = { error: "That message isn't there any more." };
const NOT_THERE = { error: "That place isn't in your chat any more." };
const NO_CREW = { error: "That crew isn't there any more." };
const COME_IN = { error: "Join the crew's chat first.", code: "not-in" };
const NO_VOTE = { error: "That vote isn't there any more." };
const NO_TRIP = { error: "That trip isn't in the chat any more." };

const friendWhere = (userId: string) => ({ status: "accepted" as const, OR: [{ requesterId: userId }, { addresseeId: userId }] });
const face = { id: true, displayName: true, avatarAt: true } as const;
type Face = { id: string; displayName: string | null; avatarAt: Date | null };
const person = (u: Face) => ({ id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null });
/** Their Chili shows chats, and chats are open where they are. */
const reachable = (u: { chatsAt: Date | null; timeZone: string | null }) => !!u.chatsAt && !closedClock(u.timeZone);

// ---------- Which chat, and who's in it ----------

type Somebody = Face & { chatsAt: Date | null; chatReceipts: boolean; timeZone: string | null };
const somebody = { ...face, chatsAt: true, chatReceipts: true, timeZone: true } as const;
/** One chat as one person may see it. */
type Chat = {
  /** As the app names it: a friend's id or "crew:<id>". */
  who: string;
  at: { pairKey: string } | { crewId: string };
  crew: { id: string; name: string } | null;
  /** The others in it whose words this person may see, and who see theirs. In a crew, only those who've come into the chat. */
  others: Somebody[];
  /** What this person sees of the room: in a crew, nothing by someone blocked or banned, and nothing from before they came in. */
  sees: Prisma.ChatMessageWhereInput;
  hidden: string[];
};
type Crewed = { crew: { id: string; name: string; members: { user: Somebody }[] }; hidden: string[]; seat: { joinedAt: Date; readAt: Date | null; gotAt: Date | null; muted: boolean } | null; room: { id: string; rev: number } | null; inIt: Set<string> };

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
  return prisma.user.findFirst({ where: { id: otherId, bannedAt: null }, select: somebody });
}

/** A crew this person is in, whether or not they've come into its chat. Null for anyone else, and for someone who's banned. */
async function crewOf(userId: string, crewId: string): Promise<Crewed | null> {
  const [crew, blocked, me] = await Promise.all([
    prisma.crew.findFirst({
      where: { id: crewId, members: { some: { userId } } },
      select: {
        id: true, name: true,
        members: { orderBy: [{ position: "asc" }, { createdAt: "asc" }], select: { user: { select: somebody } } },
        chat: { select: { id: true, rev: true, seats: { select: { userId: true, joinedAt: true, readAt: true, gotAt: true, muted: true } } } },
      },
    }),
    blockedIds(userId),
    prisma.user.findUnique({ where: { id: userId }, select: { bannedAt: true } }),
  ]);
  if (!crew || !me || me.bannedAt) return null;
  return {
    crew: { id: crew.id, name: crew.name, members: crew.members.filter((m) => !blocked.has(m.user.id)) }, hidden: [...blocked],
    seat: crew.chat?.seats.find((s) => s.userId === userId) ?? null, room: crew.chat ? { id: crew.chat.id, rev: crew.chat.rev } : null,
    inIt: new Set((crew.chat?.seats ?? []).map((s) => s.userId)),
  };
}

const crewKey = (id: string) => `crew:${id}`;
const crewIdOf = (who: string) => (who.startsWith("crew:") ? who.slice(5) : null);
const seenIn = (c: Crewed): Prisma.ChatMessageWhereInput => ({ userId: { notIn: c.hidden }, createdAt: { gte: c.seat?.joinedAt ?? new Date() } });

/** The chat, or why not. */
async function chatFor(userId: string, who: string): Promise<{ chat: Chat; no?: undefined } | { chat?: undefined; no: { status: number; body: object } }> {
  const crewId = crewIdOf(who);
  if (crewId === null) {
    const friend = await friendOf(userId, who);
    if (!friend) return { no: { status: 404, body: NOT_FRIENDS } };
    return { chat: { who, at: { pairKey: pairKey(userId, friend.id) }, crew: null, others: [friend], sees: {}, hidden: [] } };
  }
  const c = await crewOf(userId, crewId);
  if (!c) return { no: { status: 404, body: NO_CREW } };
  if (!c.seat) return { no: { status: 403, body: COME_IN } };
  const others = c.crew.members.map((m) => m.user).filter((u) => u.id !== userId && c.inIt.has(u.id) && reachable(u));
  return { chat: { who, at: { crewId }, crew: { id: c.crew.id, name: c.crew.name }, others, sees: seenIn(c), hidden: c.hidden } };
}

/** The same, starting from a room: for something in it that's asked for by its own id. */
async function chatOf(userId: string, room: { crewId: string | null; seats: { userId: string }[] }): Promise<Chat | null> {
  const who = room.crewId ? crewKey(room.crewId) : room.seats.find((s) => s.userId !== userId)?.userId;
  return who ? (await chatFor(userId, who)).chat ?? null : null;
}
const mySeat = (userId: string) => ({ seats: { some: { userId } } });

// ---------- What's shown ----------

const cardInclude = { wants: { select: { userId: true }, orderBy: { at: "asc" } } } satisfies Prisma.ChatPlaceInclude;
const showCard = (c: Prisma.ChatPlaceGetPayload<{ include: typeof cardInclude }>, hidden: string[] = []) =>
  ({ id: c.id, placeKey: c.placeKey, place: c.place, link: c.link, day: c.day, time: c.time, wants: c.wants.map((w) => w.userId).filter((id) => !hidden.includes(id)) });
type Option = { placeKey: string; place: Prisma.JsonValue };
const voteInclude = { ballots: { select: { userId: true, placeKey: true }, orderBy: { at: "asc" } } } satisfies Prisma.ChatVoteInclude;
type Vote = Prisma.ChatVoteGetPayload<{ include: typeof voteInclude }>;
const showVote = (v: Vote, viewer: string, hidden: string[] = []) => ({
  id: v.id, by: v.userId, mine: v.userId === viewer, day: v.day, time: v.time, winner: v.winner,
  options: (v.options as unknown as Option[]).map((o) => ({ ...o, voices: v.ballots.filter((b) => b.placeKey === o.placeKey && !hidden.includes(b.userId)).map((b) => b.userId) })),
});
const tripInclude = { stops: { orderBy: { createdAt: "asc" } } } satisfies Prisma.ChatTripInclude;
const showTrip = (t: Prisma.ChatTripGetPayload<{ include: typeof tripInclude }>, viewer: string, hidden: string[] = []) => ({
  id: t.id, by: t.userId, mine: t.userId === viewer, tripId: t.userId === viewer ? t.tripId : null, off: t.off, trip: t.trip,
  stops: t.stops.filter((s) => !hidden.includes(s.userId)).map((s) => ({ placeKey: s.placeKey, place: s.place, day: s.day, by: s.userId })),
});
type Shown = { id: string; userId: string; kind: string; text: string | null; cardId: string | null; voteId?: string | null; tripId?: string | null; replyTo?: string | null; editedAt?: Date | null; createdAt: Date; reactions?: { userId: string; kind: string }[] };
const showMessage = (m: Shown, viewer: string, hidden: string[] = []) => ({
  id: m.id, by: m.userId, mine: m.userId === viewer, kind: m.kind, text: m.text, cardId: m.cardId, voteId: m.voteId ?? null, tripId: m.tripId ?? null, createdAt: m.createdAt,
  replyTo: m.replyTo ?? null, edited: !!m.editedAt,
  reactions: (m.reactions ?? []).filter((r) => !hidden.includes(r.userId)).map((r) => ({ by: r.userId, mine: r.userId === viewer, kind: r.kind })),
});
const withReactions = { reactions: { select: { userId: true, kind: true }, orderBy: { at: "asc" } } } satisfies Prisma.ChatMessageInclude;

/** Everything that stops someone sending, in the order they'd want to hear it. Null: go ahead. */
async function refusal(userId: string, words: (string | null | undefined)[]): Promise<{ status: number; body: object } | null> {
  if (words.some((w) => w && isObjectionable(w))) return { status: 400, body: BLOCKED };
  if (!burstTries.take(userId) || !dayTries.take(userId)) return { status: 429, body: TOO_MANY };
  const u = await prisma.user.findUnique({ where: { id: userId }, select: { bannedAt: true } });
  return !u || u.bannedAt ? { status: 403, body: NOT_NOW } : null;
}

/**
 * The chat's room with its row held, so two sends at once can't make two, and `rev` goes up by one each time. Null when it's
 * gone, or when this person left the crew's chat (or was taken out) a moment ago.
 */
async function touch(tx: Prisma.TransactionClient, userId: string, chat: Chat, make: boolean) {
  const pair = "pairKey" in chat.at;
  // createMany with skipDuplicates: two phones starting the same chat at once both find the one room.
  if (make && pair) await tx.chatRoom.createMany({ data: [chat.at], skipDuplicates: true });
  const moved = await tx.chatRoom.updateMany({ where: chat.at, data: { rev: { increment: 1 }, lastAt: new Date() } });
  if (!moved.count) return null;
  const room = await tx.chatRoom.findFirstOrThrow({ where: chat.at });
  if (make && pair) await tx.chatSeat.createMany({ data: [userId, chat.who].map((userId) => ({ roomId: room.id, userId })), skipDuplicates: true });
  if (!pair && !(await tx.chatSeat.count({ where: { roomId: room.id, userId } }))) return null;
  return room;
}
/** Something in the room changed without anything new being said: open chats fetch it, and it doesn't move up the list. */
const touchOnly = (tx: Prisma.TransactionClient, roomId: string) => tx.chatRoom.updateMany({ where: { id: roomId }, data: { rev: { increment: 1 } } });

const clientId = z.string().trim().min(8).max(64).regex(/^[A-Za-z0-9-]+$/);
const words = z.string().trim().min(1).max(1000);

/** A phone sending the same message again after bad signal: the first one stands. Someone else's id is refused. */
async function already(id: string, userId: string, db: Prisma.TransactionClient = prisma) {
  return db.chatMessage.findUnique({ where: { id }, include: withReactions })
    .then((m) => (m ? (m.userId === userId ? m : "taken" as const) : null));
}

// ---------- The list ----------

chatsRouter.get("/chats", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const zone = validTimeZone(req.get("x-time-zone"));
  await prisma.user.updateMany({ where: { id: userId, chatsAt: null }, data: { chatsAt: new Date() } });
  // Where they are now, so an alert never follows somebody to where chats are closed.
  if (zone) await prisma.user.updateMany({ where: { id: userId, OR: [{ timeZone: null }, { timeZone: { not: zone } }] }, data: { timeZone: zone } });
  const [ships, blocked] = await Promise.all([
    prisma.friendship.findMany({ where: friendWhere(userId), select: { requesterId: true, addresseeId: true } }),
    blockedIds(userId),
  ]);
  const mine = await prisma.user.findUnique({ where: { id: userId }, select: { chatReceipts: true } });
  const ids = ships.map((s) => (s.requesterId === userId ? s.addresseeId : s.requesterId)).filter((id) => !blocked.has(id));
  const lastOne = { card: { select: { place: true, day: true } }, trip: { select: { trip: true } } } satisfies Prisma.ChatMessageInclude;
  const [friends, rooms, crewIds] = await Promise.all([
    prisma.user.findMany({ where: { id: { in: ids }, bannedAt: null }, select: somebody }),
    prisma.chatRoom.findMany({
      where: { pairKey: { in: ids.map((id) => pairKey(userId, id)) } },
      orderBy: { lastAt: "desc" },
      include: { seats: true, messages: { orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 1, include: lastOne } },
    }),
    prisma.crewMember.findMany({ where: { userId }, select: { crewId: true } }),
  ]);
  const unread = await Promise.all(rooms.map((r) => {
    const readAt = r.seats.find((s) => s.userId === userId)?.readAt;
    return prisma.chatMessage.count({ where: { roomId: r.id, userId: { not: userId }, ...(readAt ? { createdAt: { gt: readAt } } : {}) } });
  }));
  const crews = (await Promise.all(crewIds.map(async ({ crewId }) => {
    const c = await crewOf(userId, crewId);
    if (!c) return null;
    const people = c.crew.members.map((m) => ({ ...person(m.user), in: c.inIt.has(m.user.id) && reachable(m.user) }));
    const head = { crew: { id: c.crew.id, name: c.crew.name }, people, joined: !!c.seat, muted: c.seat?.muted ?? false };
    if (!c.seat || !c.room) return { row: { ...head, rev: 0, unread: 0, last: null } };
    const [last, count] = await Promise.all([
      prisma.chatMessage.findFirst({ where: { roomId: c.room.id, ...seenIn(c) }, orderBy: [{ createdAt: "desc" }, { id: "desc" }], include: lastOne }),
      crewUnread(userId, c),
    ]);
    return { row: { ...head, rev: c.room.rev, unread: count, last: last ? showLast(last, userId) : null }, got: last ? { id: c.room.id, at: last.createdAt, had: c.seat.gotAt } : undefined, at: { id: c.room.id, who: crewKey(c.crew.id), hidden: c.hidden, sees: seenIn(c) } };
  }))).filter((c) => c !== null);
  // Days this person has agreed to, in any chat they can open now: Trips shows them beside booked tables. A day back, so no time zone loses tonight's.
  const seats = new Map([...friends.flatMap((f) => { const r = rooms.find((x) => x.pairKey === pairKey(userId, f.id)); return r ? [[r.id, { who: f.id, hidden: [] as string[] }] as const] : []; }),
    ...crews.flatMap((c) => (c.at ? [[c.at.id, { who: c.at.who, hidden: c.at.hidden }] as const] : []))]);
  const agreed = await prisma.chatPlace.findMany({
    // In a crew only what this person can see: nothing left of it but words by somebody blocked, and it isn't theirs.
    where: { OR: [{ roomId: { in: [...seats.keys()] }, room: { crewId: null } }, ...crews.flatMap((c) => (c.at ? [{ roomId: c.at.id, messages: { some: c.at.sees } }] : []))], day: { gte: new Date(Date.now() - 86_400_000).toISOString().slice(0, 10) }, wants: { some: { userId } } },
    include: cardInclude, orderBy: [{ day: "asc" }, { id: "asc" }], take: 50,
  });
  await arrived(userId, [
    ...rooms.flatMap((r) => (r.messages[0] ? [{ id: r.id, at: r.messages[0].createdAt, had: r.seats.find((s) => s.userId === userId)?.gotAt ?? null }] : [])),
    ...crews.flatMap((c) => (c.got ? [c.got] : [])),
  ]);
  res.set("Cache-Control", "private, no-store").json({
    receipts: mine?.chatReceipts ?? true,
    chats: rooms.flatMap((r, i) => {
      const friend = friends.find((f) => r.pairKey === pairKey(userId, f.id)), last = r.messages[0];
      if (!friend || !last) return [];
      return [{ friend: person(friend), rev: r.rev, unread: unread[i], last: showLast(last, userId) }];
    }),
    // Every crew you're in: its chat if you've come into it, and who else has.
    crews: crews.map((c) => c.row),
    // Friends whose app can show a chat. Everyone else gets the place as a link.
    canChat: friends.filter(reachable).map((f) => f.id),
    plans: agreed.map((p) => ({ chat: seats.get(p.roomId)!.who, card: showCard(p, seats.get(p.roomId)!.hidden) })),
  });
});

const showLast = (m: Shown & { card: { place: Prisma.JsonValue; day: string | null } | null; trip: { trip: Prisma.JsonValue } | null }, viewer: string) =>
  ({ ...showMessage(m, viewer), placeName: placeNameOf(m.card?.place) || tripTitle(m.trip?.trip) || (m.kind === "stop" || m.kind === "list" ? m.text : null) || null,
    // The newest thing said is a yes, and the day stands: it was picked before that yes.
    ...(m.kind === "want" && m.card?.day ? { coming: true } : {}) });

/** Not counted: people coming in and places going on the crew's list. They're there to read, and nobody waits on you. */
const QUIET = ["in", "list"];
const crewUnread = (userId: string, c: Crewed) => prisma.chatMessage.count({
  where: { AND: [seenIn(c), { roomId: c.room!.id, userId: { not: userId }, kind: { notIn: QUIET }, ...(c.seat?.readAt ? { createdAt: { gt: c.seat.readAt } } : {}) }] },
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

// ---------- A crew's chat: in, out, quiet ----------

chatsRouter.post("/chats/crews/:id/join", requireAuth, async (req, res) => {
  const userId = me(req).userId, crewId = req.params.id;
  const c = await crewOf(userId, crewId);
  if (!c) return res.status(404).json(NO_CREW);
  if (c.seat) return res.json({ joined: true });
  if (!comeTries.take(userId)) return res.status(429).json(TOO_MANY);
  const began = await prisma.$transaction(async (tx) => {
    // The crew's row is held, so nobody can be taken out of the crew and into its chat at the same moment.
    await tx.$queryRaw`SELECT id FROM "Crew" WHERE id = ${crewId} FOR UPDATE`;
    if (!(await tx.crewMember.count({ where: { crewId, userId } }))) return null;
    const made = (await tx.chatRoom.createMany({ data: [{ crewId }], skipDuplicates: true })).count > 0;
    const room = await tx.chatRoom.update({ where: { crewId }, data: { rev: { increment: 1 } } });
    const now = new Date();
    if ((await tx.chatSeat.createMany({ data: [{ roomId: room.id, userId, joinedAt: now, readAt: now, gotAt: now }], skipDuplicates: true })).count)
      await tx.chatMessage.create({ data: { id: `in-${room.id}-${userId}-${room.rev}`, roomId: room.id, userId, kind: "in", createdAt: now } });
    return { made };
  });
  if (!began) return res.status(404).json(NO_CREW);
  res.status(201).json({ joined: true });
  // The first one in: everyone else in the crew hears that there's a chat, once. What's said in it only reaches people who come in.
  if (began.made && startOnce.take(crewId)) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    for (const { user } of c.crew.members) if (user.id !== userId && reachable(user)) {
      void pushToUser(user.id, (l) => pushText.crewChat(firstOf(from?.displayName, l), c.crew.name, l), { thread: "crews", kind: "crew", collapseId: `crew-chat-${crewId}`, data: { crewId }, from: userId });
    }
  }
});

chatsRouter.post("/chats/crews/:id/leave", requireAuth, async (req, res) => {
  await prisma.$transaction((tx) => leaveCrewChat(tx, req.params.id, me(req).userId));
  res.status(204).end();
});

chatsRouter.put("/chats/crews/:id/mute", requireAuth, async (req, res) => {
  const body = z.object({ muted: z.boolean() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That didn't work. Try again." });
  await prisma.chatSeat.updateMany({ where: { userId: me(req).userId, room: { crewId: req.params.id } }, data: { muted: body.data.muted } });
  res.json({ muted: body.data.muted });
});

// ---------- One chat ----------

chatsRouter.get("/chats/with/:friendId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  res.set("Cache-Control", "private, no-store");
  const crewId = crewIdOf(req.params.friendId);
  const c = crewId === null ? null : await crewOf(userId, crewId);
  if (crewId !== null && !c) return res.status(404).json(NO_CREW);
  const people = c ? c.crew.members.map((m) => ({ ...person(m.user), in: c.inIt.has(m.user.id) && reachable(m.user) })) : undefined;
  const crew = c ? { crew: { id: c.crew.id, name: c.crew.name }, people, joined: !!c.seat, muted: c.seat?.muted ?? false } : {};
  // Not in it: who is, and nothing of what they say.
  if (c && !c.seat) return res.json({ ...crew, canChat: true, rev: 0, messages: [], places: [], votes: [], trips: [], more: false });
  const { chat, no } = await chatFor(userId, req.params.friendId);
  if (no) return res.status(no.status).json(no.body);
  const [room, mine] = await Promise.all([
    prisma.chatRoom.findFirst({ where: chat.at, include: { seats: true, messages: { where: chat.sees, orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 1, select: { createdAt: true } } } }),
    prisma.user.findUnique({ where: { id: userId }, select: { chatReceipts: true } }),
  ]);
  const seats = chat.others.map((o) => ({ o, seat: room?.seats.find((s) => s.userId === o.id) }));
  const to = chat.crew ? chat.who : userId;
  const typers = chat.others.filter((o) => isTyping(o.id, to)).map((o) => o.id);
  // How far they've got with what you said. Read is only told when both of you share it.
  const theySaw = {
    typing: typers.length > 0, got: everyones(seats.map((s) => s.seat?.gotAt)),
    read: chat.crew ? null : mine?.chatReceipts && chat.others[0].chatReceipts ? seats[0].seat?.readAt ?? null : null,
    // A crew: who's writing, and how far each of them has read.
    ...(chat.crew ? { typers, reads: mine?.chatReceipts ? seats.flatMap(({ o, seat }) => (o.chatReceipts && seat?.readAt ? [{ by: o.id, at: seat.readAt }] : [])) : [] } : {}),
  };
  const head = { ...(chat.crew ? crew : { friend: person(chat.others[0]) }), canChat: chat.crew ? true : reachable(chat.others[0]), ...theySaw };
  if (room?.messages[0]) await arrived(userId, [{ id: room.id, at: room.messages[0].createdAt, had: room.seats.find((s) => s.userId === userId)?.gotAt ?? null }]);
  if (!room) return res.json({ ...head, rev: 0, messages: [], places: [], votes: [], trips: [], more: false });
  if (req.query.rev !== undefined && Number(req.query.rev) === room.rev) return res.json({ same: true, rev: room.rev, ...crew, ...theySaw });
  // Older ones: pass the oldest message you have as ?before=.
  const before = typeof req.query.before === "string"
    ? await prisma.chatMessage.findFirst({ where: { AND: [chat.sees, { id: req.query.before, roomId: room.id }] }, select: { id: true, createdAt: true } }) : null;
  const rows = await prisma.chatMessage.findMany({
    where: { AND: [chat.sees, { roomId: room.id }, before ? { OR: [{ createdAt: { lt: before.createdAt } }, { createdAt: before.createdAt, id: { lt: before.id } }] } : {}] },
    orderBy: [{ createdAt: "desc" }, { id: "desc" }],
    take: PAGE + 1,
    include: withReactions,
  });
  const page = rows.slice(0, PAGE).reverse();
  const [cards, votes, trips, gone] = await Promise.all([
    prisma.chatPlace.findMany({ where: { id: { in: page.flatMap((m) => (m.cardId ? [m.cardId] : [])) } }, include: cardInclude, orderBy: { createdAt: "asc" } }),
    prisma.chatVote.findMany({ where: { id: { in: page.flatMap((m) => (m.voteId ? [m.voteId] : [])) } }, include: voteInclude }),
    prisma.chatTrip.findMany({ where: { id: { in: page.flatMap((m) => (m.tripId ? [m.tripId] : [])) } }, include: tripInclude }),
    // Whoever wrote something here and has left the crew since: their name still belongs to their words.
    people ? prisma.user.findMany({ where: { id: { in: page.map((m) => m.userId).filter((id) => !people.some((p) => p.id === id)) } }, select: face }) : [],
  ]);
  res.json({
    ...head, ...(people ? { people: [...people, ...gone.map((u) => ({ ...person(u), in: false, left: true }))] } : {}),
    rev: room.rev, messages: page.map((m) => showMessage(m, userId, chat.hidden)), places: cards.map((x) => showCard(x, chat.hidden)),
    votes: votes.map((v) => showVote(v, userId, chat.hidden)), trips: trips.map((t) => showTrip(t, userId, chat.hidden)), more: rows.length > PAGE,
  });
});

/** The moment by which everyone has it. Null until the last of them does. */
const everyones = (at: (Date | null | undefined)[]) => (at.length && at.every(Boolean) ? new Date(Math.min(...at.map((d) => d!.getTime()))) : null);

const placeKey = z.string().trim().min(1).max(200);
const place = z.object({ name: z.string().trim().min(1).max(200) }).passthrough().refine((p) => JSON.stringify(p).length <= 4_000);
const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
const placeBody = z.object({
  id: clientId, placeKey, place,
  link: z.string().trim().max(1000).url().refine((u) => u.startsWith("https://")).optional(),
  /** Said with it, as the next message. */
  text: words.optional(),
  /** False when they've been already and are only recommending it. */
  want: z.boolean().default(true),
});

/** Yesterday, so a plan for tonight is still tonight's wherever the phone is. */
const lately = () => new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);

/** The same place again is the same card, unless they've already been: then it's a new night. */
async function cardOf(tx: Prisma.TransactionClient, roomId: string, key: string, place: object, link?: string) {
  const had = await tx.chatPlace.findFirst({ where: { roomId, placeKey: key, OR: [{ day: null }, { day: { gte: lately() } }] }, orderBy: { createdAt: "desc" } });
  return had
    ? tx.chatPlace.update({ where: { id: had.id }, data: { place: place as Prisma.InputJsonValue, ...(link ? { link } : {}) } })
    : tx.chatPlace.create({ data: { roomId, placeKey: key, place: place as Prisma.InputJsonValue, link: link ?? null } });
}

chatsRouter.post("/chats/with/:friendId/places", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = placeBody.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  const b = body.data;
  const { chat, no } = await toWrite(userId, req.params.friendId, [b.text, b.place.name], b.id);
  if (no) return res.status(no.status).json(no.body);
  const was = await already(b.id, userId);
  if (was === "taken") return res.status(400).json({ error: "Which place?" });
  if (was) return res.json({ message: showMessage(was, userId, chat.hidden) });
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, chat, true);
    if (!room) return null;
    // Asked again now the room is held: both copies of a doubled send can have passed the first look.
    const first = await already(b.id, userId, tx);
    if (first && first !== "taken" && first.cardId) return { m: first, room, again: true, card: await tx.chatPlace.findUniqueOrThrow({ where: { id: first.cardId }, include: cardInclude }) };
    const card = await cardOf(tx, room.id, b.placeKey, b.place, b.link);
    if (b.want) await tx.chatWant.createMany({ data: [{ cardId: card.id, userId }], skipDuplicates: true });
    const at = Date.now();
    const m = await tx.chatMessage.create({ data: { id: b.id, roomId: room.id, userId, kind: "place", cardId: card.id, createdAt: new Date(at) } });
    if (b.text) await tx.chatMessage.create({ data: { id: `${b.id}-t`, roomId: room.id, userId, kind: "text", text: b.text, createdAt: new Date(at + 1) } });
    return { m, room, again: false, card: await tx.chatPlace.findUniqueOrThrow({ where: { id: card.id }, include: cardInclude }) };
  });
  if (!out) return res.status(404).json(NO_CREW);
  res.status(201).json({ message: showMessage(out.m, userId, chat.hidden), place: showCard(out.card, chat.hidden), rev: out.room.rev });
  // Which place that Reel is about: the next person to share it has it filled in.
  if (b.link && !out.again) void rememberPlace(userId, b.link, { ...b.place, key: b.placeKey }).catch(() => {});
  if (!out.again) void tell(userId, chat, out.room.id, out.m.id, (who, l) => {
    const a = pushText.chatPlace(who, placeNameOf(b.place) || yourSpot[l], l);
    return b.text ? { ...a, body: quote(b.text) } : a;
  }, (who, l) => (b.text ? `${placeNameOf(b.place) || yourSpot[l]}. ${quote(b.text)}` : placeNameOf(b.place) || yourSpot[l]));
});

/**
 * The chat somebody wants to put something in, and whether they may. `id` is the message's: one that's there already gets its
 * answer again, whatever the limits say by now.
 */
async function toWrite(userId: string, who: string, said: (string | null | undefined)[], id?: string) {
  const { chat, no } = await chatFor(userId, who);
  if (no) return { no };
  if (!chat.crew && !reachable(chat.others[0])) return { no: { status: 409, body: OLD_APP } };
  if (id && (await prisma.chatMessage.count({ where: { id, userId } }))) return { chat };
  const stop = await refusal(userId, said);
  return stop ? { no: stop } : { chat };
}

chatsRouter.post("/chats/with/:friendId/messages", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ id: clientId, text: words, replyTo: z.string().max(80).optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Messages are 1 to 1,000 characters." });
  const { id, text, replyTo } = body.data;
  const { chat, no } = await toWrite(userId, req.params.friendId, [text], id);
  if (no) return res.status(no.status).json(no.body);
  const was = await already(id, userId);
  if (was === "taken") return res.status(400).json({ error: "Messages are 1 to 1,000 characters." });
  if (was) return res.json({ message: showMessage(was, userId, chat.hidden) });
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, chat, true);
    if (!room) return null;
    const first = await already(id, userId, tx);
    if (first && first !== "taken") return { room, m: first, again: true };
    // Only an answer to something in this chat. One that's just been taken back: the words still go.
    const to = replyTo ? await tx.chatMessage.findFirst({ where: { AND: [chat.sees, { id: replyTo, roomId: room.id }] }, select: { id: true } }) : null;
    return { room, again: false, m: await tx.chatMessage.create({ data: { id, roomId: room.id, userId, kind: "text", text, replyTo: to?.id ?? null }, include: withReactions }) };
  });
  if (!out) return res.status(404).json(NO_CREW);
  typing.delete(typingKey(userId, chat.who));
  res.status(201).json({ message: showMessage(out.m, userId, chat.hidden), rev: out.room.rev });
  if (!out.again) void tell(userId, chat, out.room.id, out.m.id, (who) => ({ title: who, body: quote(text) }), () => quote(text));
});

chatsRouter.post("/chats/with/:friendId/read", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Up to the newest message on screen, so one that lands in the same second is still unread. Older apps don't say which.
  const crewId = crewIdOf(req.params.friendId);
  const room = crewId !== null ? { crewId } : { pairKey: pairKey(userId, req.params.friendId) };
  const upTo = z.object({ upTo: z.string().max(80) }).safeParse(req.body);
  const seen = upTo.success ? await prisma.chatMessage.findFirst({ where: { id: upTo.data.upTo, room: { ...room, ...mySeat(userId) } }, select: { createdAt: true } }) : null;
  if (upTo.success && !seen) return res.status(204).end();
  const readAt = seen?.createdAt ?? new Date();
  await prisma.chatSeat.updateMany({ where: { userId, room, OR: [{ readAt: null }, { readAt: { lt: readAt } }] }, data: { readAt } });
  res.status(204).end();
});

chatsRouter.post("/chats/with/:friendId/typing", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Said and forgotten: no answer worth waiting for, and only somebody in the chat ever asks.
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
  const { chat, no } = await chatFor(userId, req.params.friendId);
  if (no) return res.status(no.status).json(no.body);
  const has = q.data.replace(/[\\%_]/g, "\\$&");
  const rows = await prisma.chatMessage.findMany({
    where: { AND: [chat.sees, { room: chat.at, kind: "text", text: { contains: has, mode: "insensitive" } }] },
    orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 50, include: withReactions,
  });
  res.set("Cache-Control", "private, no-store").json({ messages: rows.map((m) => showMessage(m, userId, chat.hidden)) });
});

// ---------- One message ----------

const inRoom = { room: { include: { seats: { select: { userId: true } } } } } as const;

/** A message in a chat this person can see now, and that chat. */
async function messageFor(userId: string, id: string) {
  const m = await prisma.chatMessage.findFirst({ where: { id, room: mySeat(userId) }, include: inRoom });
  const chat = m ? await chatOf(userId, m.room) : null;
  if (!m || !chat || !(await prisma.chatMessage.count({ where: { AND: [chat.sees, { id }] } }))) return null;
  return { m, chat };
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
  res.json({ message: showMessage(m, userId, at.chat.hidden) });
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
  res.json({ message: showMessage(m, userId, at.chat.hidden) });
});

chatsRouter.delete("/chats/messages/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const m = await prisma.chatMessage.findUnique({ where: { id: req.params.id }, select: { userId: true, kind: true } });
  if (!m) return res.status(204).end();
  if (m.userId !== userId || !["text", "place", "vote", "trip"].includes(m.kind)) return res.status(403).json({ error: "Only the person who wrote it can take it back." });
  // A place with a day still ahead is a plan: whoever's in it hears that it's off, or they could turn up alone.
  const at = m.kind === "place" ? await messageFor(userId, req.params.id) : null;
  const card = at?.m.cardId ? await prisma.chatPlace.findUnique({ where: { id: at.m.cardId }, include: cardInclude }) : null;
  const went = await removeMessage(req.params.id);
  res.status(204).end();
  if (!went || !at || !card?.day) return;
  const { day, time } = card, mine = await prisma.user.findUnique({ where: { id: userId }, select: { timeZone: true } });
  if (!stillAhead(day, time, mine?.timeZone ?? null)) return;
  tellOff(userId, at.chat, at.m.roomId, card, day, time);
});

/** Whoever was going hears that it's off. The same alert as the day's own, so "picked the day" doesn't stay on the lock screen beside it. */
function tellOff(userId: string, chat: Chat, roomId: string, card: { id: string; place: Prisma.JsonValue; wants: { userId: string }[] }, day: string, time: string | null) {
  void tell(userId, chat, roomId, `day-${card.id}`, (who, l) => pushText.chatOff(who, placeNameOf(card.place) || yourSpot[l], dayWords(day, time, l), l),
    (who, l) => `${pushText.chatOff(who, placeNameOf(card.place) || yourSpot[l], "", l).title}, ${dayWords(day, time, l)}`, new Set(card.wants.map((w) => w.userId)));
}

// ---------- A place's own state ----------

/** True when something this person can see in the chat is about it: in a crew, a card from before they came in isn't theirs. */
const told = async (chat: Chat, about: Prisma.ChatMessageWhereInput) => !chat.crew || (await prisma.chatMessage.count({ where: { AND: [chat.sees, about] } })) > 0;

/** The card, if it's in a chat this person can see now, and that chat. */
async function cardFor(userId: string, cardId: string) {
  const card = await prisma.chatPlace.findFirst({ where: { id: cardId, room: mySeat(userId) }, include: inRoom });
  const chat = card ? await chatOf(userId, card.room) : null;
  return card && chat && (await told(chat, { cardId })) ? { card, chat } : null;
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
    const room = await touch(tx, userId, at.chat, false);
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
  res.json({ place: showCard(out.card, at.chat.hidden), rev: out.room.rev });
  // In a crew, only the ones who are going hear that somebody else is.
  const going = new Set(out.card.wants.map((w) => w.userId));
  const place = (l: Lang) => placeNameOf(out.card.place) || yourSpot[l], { day, time: hour } = out.card;
  if (out.isNew && going.size > 1) void tell(userId, at.chat, out.room.id, `want-${out.card.id}`,
    (who, l) => (day ? pushText.chatComing(who, place(l), dayWords(day, hour, l), l) : pushText.chatBoth(who, place(l), l)),
    (who, l) => (day ? `${pushText.chatComing(who, "", "", l).title}. ${place(l)}, ${dayWords(day, hour, l)}` : `${pushText.chatBoth(who, "", l).title}. ${place(l)}`), going);

});

chatsRouter.put("/chats/places/:cardId/day", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ day: z.string().refine(isDay).nullable(), time: time.nullable().optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which day?" });
  const at = await cardFor(userId, req.params.cardId);
  if (!at) return res.status(404).json(NOT_THERE);
  const no = await refusal(userId, []);
  if (no) return res.status(no.status).json(no.body);
  const day = body.data.day, hour = day ? body.data.time ?? null : null;
  const mine = await prisma.user.findUnique({ where: { id: userId }, select: { timeZone: true } });
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, at.chat, false);
    const now = room && await tx.chatPlace.findUnique({ where: { id: at.card.id } });
    if (!room || !now) return null;
    const changed = now.day !== day || now.time !== hour;
    const off = !day && now.day && stillAhead(now.day, now.time, mine?.timeZone ?? null) ? { day: now.day, time: now.time } : null;
    if (changed) {
      await tx.chatPlace.update({ where: { id: now.id }, data: { day, time: hour } });
      // One line per place for the day: the newest replaces the one before.
      await tx.chatMessage.deleteMany({ where: { cardId: now.id, kind: { in: ["day", "off"] } } });
      // A day still ahead taken off again is a plan called off: the place stays, with a line that says so. After the day it only means nobody went.
      if (off) await tx.chatMessage.create({ data: { id: `off-${now.id}-${room.rev}`, roomId: room.id, userId, kind: "off", cardId: now.id } });
      if (day) {
        await tx.chatWant.createMany({ data: [{ cardId: now.id, userId }], skipDuplicates: true });
        await tx.chatMessage.create({ data: { id: `day-${now.id}-${room.rev}`, roomId: room.id, userId, kind: "day", cardId: now.id } });
      }
    }
    return { room, changed, off, card: await tx.chatPlace.findUniqueOrThrow({ where: { id: now.id }, include: cardInclude }) };
  });
  if (!out) return res.status(404).json(NOT_THERE);
  res.json({ place: showCard(out.card, at.chat.hidden), rev: out.room.rev });
  if (out.changed && day) void tell(userId, at.chat, out.room.id, `day-${out.card.id}`, (who, l) => pushText.chatDay(who, placeNameOf(out.card.place) || yourSpot[l], dayWords(day, hour, l), l),
    (_, l) => `${placeNameOf(out.card.place) || yourSpot[l]}, ${dayWords(day, hour, l)}`);
  if (out.off) tellOff(userId, at.chat, out.room.id, out.card, out.off.day, out.off.time);
});

// ---------- "Where on Thursday?" ----------

chatsRouter.post("/chats/with/:friendId/votes", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({
    id: clientId, options: z.array(z.object({ placeKey, place })).min(2).max(5),
    day: z.string().refine(isDay).optional(), time: time.optional(),
  }).refine((b) => new Set(b.options.map((o) => o.placeKey)).size === b.options.length).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Pick two to five places." });
  const b = body.data;
  const { chat, no } = await toWrite(userId, req.params.friendId, b.options.map((o) => o.place.name), b.id);
  if (no) return res.status(no.status).json(no.body);
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, chat, true);
    if (!room) return null;
    const first = await already(b.id, userId, tx);
    if (first === "taken" || (first && !first.voteId)) return "taken" as const;
    if (!first) await tx.chatVote.create({ data: { id: b.id, roomId: room.id, userId, day: b.day ?? null, time: b.day ? b.time ?? null : null, options: b.options as unknown as Prisma.InputJsonValue } });
    const m = first ?? await tx.chatMessage.create({ data: { id: b.id, roomId: room.id, userId, kind: "vote", voteId: b.id } });
    return { room, m, again: !!first, vote: await tx.chatVote.findUniqueOrThrow({ where: { id: b.id }, include: voteInclude }) };
  });
  if (out === "taken") return res.status(400).json({ error: "Pick two to five places." });
  if (!out) return res.status(404).json(NO_CREW);
  res.status(201).json({ message: showMessage(out.m, userId, chat.hidden), vote: showVote(out.vote, userId, chat.hidden), rev: out.room.rev });
  const names = b.options.map((o) => placeNameOf(o.place)).join(", ");
  if (!out.again) void tell(userId, chat, out.room.id, b.id, (who, l) => ({ title: pushText.chatVote(who, b.day ? dayWords(b.day, null, l) : null, l), body: names }),
    (who, l) => `${pushText.chatVote(who, b.day ? dayWords(b.day, null, l) : null, l)} ${names}`);
});

async function voteFor(userId: string, id: string) {
  const vote = await prisma.chatVote.findFirst({ where: { id, room: mySeat(userId) }, include: { ...inRoom, ...voteInclude } });
  const chat = vote ? await chatOf(userId, vote.room) : null;
  return vote && chat && (await told(chat, { voteId: id })) ? { vote, chat } : null;
}

chatsRouter.put("/chats/votes/:id", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ placeKey: placeKey.nullable() }).safeParse(req.body);
  const at = await voteFor(userId, req.params.id);
  if (!at) return res.status(404).json(NO_VOTE);
  const key = body.success ? body.data.placeKey : undefined;
  if (key === undefined || (key && !(at.vote.options as unknown as Option[]).some((o) => o.placeKey === key))) return res.status(400).json({ error: "Which place?" });
  const no = await refusal(userId, []);
  if (no) return res.status(no.status).json(no.body);
  const vote = await prisma.$transaction(async (tx) => {
    // The room's row is held, so a voice can't land on a vote that's being settled.
    if (!(await touch(tx, userId, at.chat, false)) || !(await tx.chatVote.count({ where: { id: at.vote.id, winner: null } }))) return null;
    if (key) await tx.chatBallot.upsert({ where: { voteId_userId: { voteId: at.vote.id, userId } }, create: { voteId: at.vote.id, userId, placeKey: key }, update: { placeKey: key, at: new Date() } });
    else await tx.chatBallot.deleteMany({ where: { voteId: at.vote.id, userId } });
    return tx.chatVote.findUniqueOrThrow({ where: { id: at.vote.id }, include: voteInclude });
  });
  if (!vote) return res.status(409).json({ error: "That one's been decided." });
  res.json({ vote: showVote(vote, userId, at.chat.hidden) });
});

/** The winner becomes the plan: its card, the day that was asked about, and everyone who voted for it wants to go. */
chatsRouter.post("/chats/votes/:id/settle", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ placeKey: placeKey.optional() }).safeParse(req.body ?? {});
  const at = await voteFor(userId, req.params.id);
  if (!at || !body.success) return res.status(404).json(NO_VOTE);
  const no = await refusal(userId, []);
  if (no) return res.status(no.status).json(no.body);
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, at.chat, false);
    const vote = room && await tx.chatVote.findUnique({ where: { id: at.vote.id }, include: voteInclude });
    if (!room || !vote) return "gone" as const;
    if (vote.winner) return "done" as const;
    const seats = (await tx.chatSeat.findMany({ where: { roomId: room.id }, select: { userId: true } })).map((s) => s.userId);
    const voices = vote.ballots.filter((b) => seats.includes(b.userId));
    // Whoever asked decides when it's over. Anyone can once everybody has voted, or when whoever asked has left.
    if (vote.userId !== userId && seats.includes(vote.userId) && !seats.every((s) => voices.some((b) => b.userId === s))) return "wait" as const;
    const options = vote.options as unknown as Option[], count = (k: string) => voices.filter((b) => b.placeKey === k).length;
    const top = Math.max(...options.map((o) => count(o.placeKey))), best = options.filter((o) => count(o.placeKey) === top);
    if (!top) return "none" as const;
    if (best.length > 1 && !body.data.placeKey) return "tie" as const;
    const win = best.length > 1 ? best.find((o) => o.placeKey === body.data.placeKey) : best[0];
    if (!win) return "tie" as const;
    await tx.chatVote.update({ where: { id: vote.id }, data: { winner: win.placeKey } });
    const card = await cardOf(tx, room.id, win.placeKey, win.place as object);
    if (vote.day) await tx.chatPlace.update({ where: { id: card.id }, data: { day: vote.day, time: vote.time } });
    await tx.chatWant.createMany({ data: voices.filter((b) => b.placeKey === win.placeKey).map((b) => ({ cardId: card.id, userId: b.userId })), skipDuplicates: true });
    const m = await tx.chatMessage.create({ data: { id: `won-${vote.id}`, roomId: room.id, userId, kind: "place", cardId: card.id } });
    return { room, m, day: vote.day, time: vote.time, name: placeNameOf(win.place), vote: await tx.chatVote.findUniqueOrThrow({ where: { id: vote.id }, include: voteInclude }), card: await tx.chatPlace.findUniqueOrThrow({ where: { id: card.id }, include: cardInclude }) };
  });
  if (out === "gone") return res.status(404).json(NO_VOTE);
  if (out === "done") return res.status(409).json({ error: "That one's been decided." });
  if (out === "wait") return res.status(403).json({ error: "Whoever asked decides, or anyone once you've all voted." });
  if (out === "none") return res.status(409).json({ error: "Nobody has voted yet." });
  if (out === "tie") return res.status(409).json({ error: "It's a tie. Pick one of the two.", code: "tie" });
  res.status(201).json({ message: showMessage(out.m, userId, at.chat.hidden), vote: showVote(out.vote, userId, at.chat.hidden), place: showCard(out.card, at.chat.hidden), rev: out.room.rev });
  const when = (l: Lang) => [out.name || yourSpot[l], out.day ? dayWords(out.day, out.time, l) : ""].filter(Boolean).join(", ");
  void tell(userId, at.chat, out.room.id, out.m.id, (_, l) => ({ title: when(l), body: pushText.chatWon(l) }), (_, l) => `${when(l)}. ${pushText.chatWon(l)}`);
});

// ---------- A trip in the chat ----------

/** Places and days only. Whatever else a phone sends with a trip (whose tip it was, what the calendar said) is left out here. */
const tripBody = z.object({
  title: z.string().trim().min(1).max(200), first: z.string().refine(isDay), last: z.string().refine(isDay),
  days: z.array(z.object({
    day: z.string().refine(isDay),
    stops: z.array(z.object({
      placeKey, name: z.string().trim().min(1).max(200), kind: z.string().max(20), slot: z.number().int().min(0).max(9).optional(),
      city: z.string().max(100).default(""), country: z.string().max(3).default(""), lat: z.number().min(-90).max(90), lng: z.number().min(-180).max(180),
    })).max(20),
  })).max(60),
});
const tripTitle = (t: unknown): string => { const n = (t as { title?: unknown } | null | undefined)?.title; return typeof n === "string" ? n.slice(0, 120) : ""; };
const tripKey = z.string().regex(/^[A-Za-z0-9-]{8,64}$/);

chatsRouter.post("/chats/with/:friendId/trips", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ id: clientId, tripId: tripKey, trip: tripBody }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That trip didn't look right." });
  const b = body.data;
  const { chat, no } = await toWrite(userId, req.params.friendId, [b.trip.title], b.id);
  if (no) return res.status(no.status).json(no.body);
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, chat, true);
    if (!room) return null;
    const first = await already(b.id, userId, tx);
    if (first === "taken" || (first && !first.tripId)) return "taken" as const;
    const key = { roomId_userId_tripId: { roomId: room.id, userId, tripId: b.tripId } };
    // The same trip again is the same card, with what people added to it.
    const card = await tx.chatTrip.upsert({ where: key, create: { id: b.id, roomId: room.id, userId, tripId: b.tripId, trip: b.trip }, update: { trip: b.trip, off: false }, include: tripInclude });
    const m = first ?? await tx.chatMessage.create({ data: { id: b.id, roomId: room.id, userId, kind: "trip", tripId: card.id } });
    return { room, m, again: !!first, card };
  });
  if (out === "taken") return res.status(400).json({ error: "That trip didn't look right." });
  if (!out) return res.status(404).json(NO_CREW);
  res.status(201).json({ message: showMessage(out.m, userId, chat.hidden), trip: showTrip(out.card, userId, chat.hidden), rev: out.room.rev });
  if (!out.again) void tell(userId, chat, out.room.id, b.id, (who, l) => ({ title: pushText.chatTrip(who, l), body: b.trip.title }), (who, l) => `${pushText.chatTrip(who, l)}: ${b.trip.title}`);
});

async function tripFor(userId: string, cardId: string) {
  const card = await prisma.chatTrip.findFirst({ where: { id: cardId, room: mySeat(userId) }, include: { ...inRoom, ...tripInclude } });
  const chat = card ? await chatOf(userId, card.room) : null;
  return card && chat && !chat.hidden.includes(card.userId) && (await told(chat, { tripId: cardId })) ? { card, chat } : null;
}
const MOST_STOPS = 40;

chatsRouter.post("/chats/trips/:cardId/stops", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ placeKey, place, day: z.string().refine(isDay).optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  const b = body.data, at = await tripFor(userId, req.params.cardId);
  if (!at || at.card.off) return res.status(404).json(NO_TRIP);
  const no = await refusal(userId, [b.place.name]);
  if (no) return res.status(no.status).json(no.body);
  const planned = (at.card.trip as unknown as z.infer<typeof tripBody>).days.some((d) => d.stops.some((s) => s.placeKey === b.placeKey));
  const out = await prisma.$transaction(async (tx) => {
    const room = await touch(tx, userId, at.chat, false);
    if (!room || !(await tx.chatTrip.count({ where: { id: at.card.id } }))) return null;
    if ((await tx.chatTripStop.count({ where: { cardId: at.card.id } })) >= MOST_STOPS) return "full" as const;
    const isNew = !planned && (await tx.chatTripStop.createMany({ data: [{ cardId: at.card.id, placeKey: b.placeKey, place: b.place as Prisma.InputJsonValue, day: b.day ?? null, userId }], skipDuplicates: true })).count > 0;
    if (isNew) await tx.chatMessage.create({ data: { id: `stop-${at.card.id}-${room.rev}`, roomId: room.id, userId, kind: "stop", tripId: at.card.id, text: b.place.name } });
    return { room, isNew, card: await tx.chatTrip.findUniqueOrThrow({ where: { id: at.card.id }, include: tripInclude }) };
  });
  if (out === "full") return res.status(409).json({ error: "That's as many places as a trip in a chat can take." });
  if (!out) return res.status(404).json(NO_TRIP);
  res.status(201).json({ trip: showTrip(out.card, userId, at.chat.hidden), rev: out.room.rev });
  if (out.isNew) void tell(userId, at.chat, out.room.id, `stop-${at.card.id}`, (who, l) => ({ title: pushText.chatStop(who, b.place.name, l), body: tripTitle(out.card.trip) }), (who, l) => `${pushText.chatStop(who, b.place.name, l)}. ${tripTitle(out.card.trip)}`);
});

chatsRouter.delete("/chats/trips/:cardId/stops/:key", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const at = await tripFor(userId, req.params.cardId);
  if (!at) return res.status(404).json(NO_TRIP);
  const stop = at.card.stops.find((s) => s.placeKey === req.params.key);
  if (stop && stop.userId !== userId && at.card.userId !== userId) return res.status(403).json({ error: "Only whoever added it, or whose trip it is, can take it off." });
  if (stop) await prisma.$transaction(async (tx) => {
    await touchOnly(tx, at.card.roomId);
    await tx.chatTripStop.deleteMany({ where: { cardId: at.card.id, placeKey: stop.placeKey } });
    // Its line in the chat goes too: the newest one with that name from whoever added it.
    const line = await tx.chatMessage.findFirst({ where: { tripId: at.card.id, kind: "stop", userId: stop.userId, text: placeNameOf(stop.place) }, orderBy: { createdAt: "desc" }, select: { id: true } });
    if (line) await tx.chatMessage.deleteMany({ where: { id: line.id } });
  });
  const card = await prisma.chatTrip.findUnique({ where: { id: at.card.id }, include: tripInclude });
  if (!card) return res.status(404).json(NO_TRIP);
  res.json({ trip: showTrip(card, userId, at.chat.hidden) });
});

/** Its owner changed the trip, or it's off. Every chat it's in follows, with one quiet line and no alert. */
chatsRouter.put("/chats/my-trips/:tripId", requireAuth, async (req, res) => {
  const userId = me(req).userId, key = tripKey.safeParse(req.params.tripId);
  const body = z.object({ trip: tripBody.nullable(), tripId: tripKey.optional() }).safeParse(req.body);
  if (!key.success || !body.success) return res.status(400).json({ error: "That trip didn't look right." });
  const { trip, tripId } = body.data;
  const cards = await prisma.chatTrip.findMany({ where: { userId, tripId: key.data, room: mySeat(userId) }, select: { id: true, roomId: true } });
  if (!cards.length) return res.json({ chats: 0 });
  const no = await refusal(userId, [trip?.title]);
  if (no) return res.status(no.status).json(no.body);
  let changed = 0;
  for (const c of cards) {
    await prisma.$transaction(async (tx) => {
      await touchOnly(tx, c.roomId);
      const was = await tx.chatTrip.findUnique({ where: { id: c.id } });
      if (!was) return;
      const id = tripId ?? was.tripId;
      // The new one was sent here on its own already: then this card is the old one.
      const twin = id !== was.tripId && (await tx.chatTrip.count({ where: { roomId: c.roomId, userId, tripId: id } })) > 0;
      const same = !!trip && !was.off && !twin && JSON.stringify(sorted(was.trip)) === JSON.stringify(sorted(trip));
      await tx.chatTrip.update({ where: { id: c.id }, data: twin || !trip ? { off: true } : { trip, off: false, tripId: id } });
      if (same || (!trip && was.off)) return;
      changed++;
      if (!trip) return;
      await tx.chatMessage.deleteMany({ where: { tripId: c.id, kind: "tripnew" } });
      await tx.chatMessage.create({ data: { id: `tripnew-${c.id}-${Date.now()}`, roomId: c.roomId, userId, kind: "tripnew", tripId: c.id } });
    });
  }
  res.json({ chats: changed });
});

/** For the trip's own page: what friends added to it, in every chat it's in that its owner is still in. */
chatsRouter.get("/chats/my-trips/:tripId", requireAuth, async (req, res) => {
  const userId = me(req).userId, hidden = await blockedIds(userId);
  const stops = await prisma.chatTripStop.findMany({
    where: { userId: { notIn: [...hidden, userId] }, trip: { userId, tripId: req.params.tripId, room: mySeat(userId) } }, orderBy: { createdAt: "asc" }, take: 200,
  });
  const people = await prisma.user.findMany({ where: { id: { in: stops.map((s) => s.userId) } }, select: { id: true, displayName: true } });
  // The same place from two chats is one place.
  const once = stops.filter((s, i) => stops.findIndex((o) => o.placeKey === s.placeKey) === i);
  res.set("Cache-Control", "private, no-store").json({ stops: once.map((s) => ({ placeKey: s.placeKey, place: s.place, day: s.day, by: s.userId, name: people.find((p) => p.id === s.userId)?.displayName ?? null })) });
});

/** The database keeps an object's keys in its own order. */
function sorted(x: unknown): unknown {
  if (Array.isArray(x)) return x.map(sorted);
  if (x && typeof x === "object") return Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1)).map(([k, v]) => [k, sorted(v)]));
  return x;
}

// ---------- Alerts ----------

const quote = (t: string) => (t.length > 160 ? `${t.slice(0, 157)}...` : t);

/**
 * One alert each, under the sender's name, or under the crew's with the sender's name in front of the words. A muted friend's
 * never arrives (pushToUser), nor a silenced crew's, nor any with Messages switched off, nor one where chats are closed.
 * Each message is its own alert, stacked by chat on the lock screen, so an earlier one isn't lost under the next.
 */
async function tell(fromId: string, chat: Chat, roomId: string, messageId: string, alert: (who: string, l: Lang) => { title: string; body: string }, inCrew: (who: string, l: Lang) => string, only?: Set<string>) {
  try {
    const from = await prisma.user.findUnique({ where: { id: fromId }, select: { displayName: true } });
    const quiet = chat.crew ? new Set((await prisma.chatSeat.findMany({ where: { roomId, muted: true }, select: { userId: true } })).map((s) => s.userId)) : new Set<string>();
    await Promise.all(chat.others.filter((o) => reachable(o) && !quiet.has(o.id) && (!only || !chat.crew || only.has(o.id))).map(async (o) => {
      const badge = await waitingFor(o.id);
      await pushToUser(o.id, (l) => {
        const who = firstOf(from?.displayName, l);
        if (!chat.crew) return alert(who, l);
        // "Priya: Nina. Obviously." and "Priya sent a trip: Lisbon": the name comes once.
        const words = inCrew(who, l);
        return { title: chat.crew.name, body: words.startsWith(who) ? words : `${who}: ${words}` };
      }, { thread: `chat-${roomId}`, kind: "chat", collapseId: `chat-${messageId}`, data: { friendId: chat.crew ? chat.who : fromId, messageId, ...(chat.crew ? { crewId: chat.crew.id, crewName: chat.crew.name } : {}) }, from: fromId, badge });
    }));
  } catch (e) { console.error("chat alert failed", e); }
}
