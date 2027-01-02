import type { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { blockedIds } from "./social.js";
import type { Lang } from "./pushText.js";
import { validTimeZone } from "./archetype.js";

/** Chats: the rules that don't need a request. The routes are in routes/chats.ts. */

export const pairKey = (a: string, b: string) => [a, b].sort().join(":");

export const placeNameOf = (place: unknown): string => {
  const n = (place as { name?: unknown } | null | undefined)?.name;
  return typeof n === "string" ? n.trim().slice(0, 120) : "";
};

/** True for a real calendar day written YYYY-MM-DD (not 2027-02-30). */
export function isDay(s: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const d = new Date(`${s}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === s;
}

/** Whether a plan is still ahead, by this clock. Without an hour it is until the day is over. No clock: the day itself still counts everywhere. */
export function stillAhead(day: string, time: string | null, timeZone: string | null, now = new Date()): boolean {
  const zone = validTimeZone(timeZone ?? undefined);
  if (!zone) return day >= new Date(now.getTime() - 12 * 3_600_000).toISOString().slice(0, 10);
  const p = Object.fromEntries(new Intl.DateTimeFormat("en-GB", { timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).formatToParts(now).map((x) => [x.type, x.value]));
  return `${day} ${time ?? "23:59"}` >= `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute}`;
}

/** "Friday 8 January, 20:00", in the reader's language. The day is the place's own, so no time zone moves it. */
export function dayWords(day: string, time: string | null, l: Lang): string {
  const locale = { en: "en-GB", es: "es", "pt-BR": "pt-BR", "pt-PT": "pt-PT", pl: "pl" }[l];
  // en-GB has no comma after the weekday in some Node versions and one in others: ours never does.
  const words = new Intl.DateTimeFormat(locale, { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${day}T00:00:00Z`));
  const date = l === "en" ? words.replace(",", "") : words;
  return time ? `${date}, ${time}` : date;
}

/**
 * Takes one message out of a chat, for everyone. A place nobody mentions any more goes with it, and so does what it put
 * there: a vote, a trip. Two friends' room with nothing left in it goes too, so an empty one starts again from the beginning;
 * a crew's stays, because people have chosen to be in it. True when a place went with it.
 */
export async function removeMessage(id: string): Promise<boolean> {
  return prisma.$transaction(async (tx) => {
    let placeWent = false;
    const m = await tx.chatMessage.findUnique({ where: { id }, select: { roomId: true, cardId: true, voteId: true, tripId: true, kind: true } });
    if (!m) return false;
    await tx.$queryRaw`SELECT id FROM "ChatRoom" WHERE id = ${m.roomId} FOR UPDATE`;
    await tx.chatMessage.deleteMany({ where: { id } });
    // The place stays while someone's "sent" line for it does. "Wants to go" and "picked a day" can't carry it alone.
    if (m.kind === "place" && m.cardId && !(await tx.chatMessage.count({ where: { cardId: m.cardId, kind: "place" } }))) {
      placeWent = (await tx.chatPlace.deleteMany({ where: { id: m.cardId } })).count > 0;
    }
    if (m.kind === "vote" && m.voteId) await tx.chatVote.deleteMany({ where: { id: m.voteId } });
    if (m.kind === "trip" && m.tripId && !(await tx.chatMessage.count({ where: { tripId: m.tripId, kind: "trip" } }))) await tx.chatTrip.deleteMany({ where: { id: m.tripId } });
    if ((await tx.chatMessage.count({ where: { roomId: m.roomId } })) || (await tx.chatRoom.count({ where: { id: m.roomId, crewId: { not: null } } }))) await tx.chatRoom.update({ where: { id: m.roomId }, data: { rev: { increment: 1 } } });
    else await tx.chatRoom.delete({ where: { id: m.roomId } });
    return placeWent;
  });
}

/**
 * Out of a crew's chat: by choice, by leaving the crew, or by being taken out of it. What they said stays for those who heard
 * it; what they wanted and voted for doesn't. A chat with nobody in it goes, with everything in it.
 */
export async function leaveCrewChat(tx: Prisma.TransactionClient, crewId: string, userId: string): Promise<void> {
  const room = await tx.chatRoom.findUnique({ where: { crewId }, select: { id: true } });
  if (!room) return;
  await tx.$queryRaw`SELECT id FROM "ChatRoom" WHERE id = ${room.id} FOR UPDATE`;
  if (!(await tx.chatSeat.deleteMany({ where: { roomId: room.id, userId } })).count) return;
  await tx.chatWant.deleteMany({ where: { userId, card: { roomId: room.id } } });
  await tx.chatBallot.deleteMany({ where: { userId, vote: { roomId: room.id, winner: null } } });
  if (await tx.chatSeat.count({ where: { roomId: room.id } })) await tx.chatRoom.update({ where: { id: room.id }, data: { rev: { increment: 1 } } });
  else await tx.chatRoom.delete({ where: { id: room.id } });
}

/** What these people may see of each other has changed (a block, a ban): any crew chat one of them is in is fetched afresh. */
export async function stirCrewChats(userIds: string[]): Promise<void> {
  await prisma.chatRoom.updateMany({ where: { crewId: { not: null }, seats: { some: { userId: { in: userIds } } } }, data: { rev: { increment: 1 } } });
}

/** After an account has gone: places in crew chats that nothing speaks of any more, and chats with nobody left in them. */
export async function tidyCrewChats(roomIds: string[]): Promise<void> {
  if (!roomIds.length) return;
  await prisma.chatPlace.deleteMany({ where: { roomId: { in: roomIds }, messages: { none: {} } } });
  await prisma.chatRoom.deleteMany({ where: { id: { in: roomIds }, crewId: { not: null }, seats: { none: {} } } });
  await prisma.chatRoom.updateMany({ where: { id: { in: roomIds } }, data: { rev: { increment: 1 } } });
}

/** The number on the app icon: chats with something unread, and friend requests waiting. The app counts it the same way. */
export async function waitingFor(userId: string): Promise<number> {
  const [asks, you, seats, muted] = await Promise.all([
    prisma.friendship.count({ where: { addresseeId: userId, status: "pending" } }),
    prisma.user.findUnique({ where: { id: userId }, select: { chatsAt: true } }),
    prisma.chatSeat.findMany({ where: { userId }, select: { roomId: true, readAt: true, joinedAt: true, muted: true, room: { select: { crewId: true, seats: { select: { userId: true } } } } } }),
    prisma.friendMute.findMany({ where: { userId }, select: { mutedId: true } }),
  ]);
  // No chats where this person is: nothing in them counts.
  if (!you?.chatsAt) return asks;
  const quiet = new Set(muted.map((m) => m.mutedId));
  const loud = seats.filter((s) => (s.room.crewId ? !s.muted : !s.room.seats.some((o) => o.userId !== userId && quiet.has(o.userId))));
  const hidden = loud.some((s) => s.room.crewId) ? [...(await blockedIds(userId))] : [];
  const unread = await Promise.all(loud.map((s) =>
    prisma.chatMessage.findFirst({
      where: s.room.crewId
        ? { roomId: s.roomId, userId: { notIn: [...hidden, userId] }, kind: { notIn: ["in", "list"] }, createdAt: { gt: s.readAt ?? s.joinedAt } }
        : { roomId: s.roomId, userId: { not: userId }, ...(s.readAt ? { createdAt: { gt: s.readAt } } : {}) },
      select: { id: true },
    })));
  return asks + unread.filter(Boolean).length;
}
