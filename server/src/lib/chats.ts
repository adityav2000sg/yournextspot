import { prisma } from "../prisma.js";
import type { Lang } from "./pushText.js";

/** Chats about places: the rules that don't need a request. The routes are in routes/chats.ts. */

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

/** "Friday 8 January, 20:00", in the reader's language. The day is the place's own, so no time zone moves it. */
export function dayWords(day: string, time: string | null, l: Lang): string {
  const locale = { en: "en-GB", es: "es", "pt-BR": "pt-BR", "pt-PT": "pt-PT", pl: "pl" }[l];
  // en-GB has no comma after the weekday in some Node versions and one in others: ours never does.
  const words = new Intl.DateTimeFormat(locale, { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${day}T00:00:00Z`));
  const date = l === "en" ? words.replace(",", "") : words;
  return time ? `${date}, ${time}` : date;
}

/**
 * Takes one message out of a chat, for both people. A place nobody mentions any more goes with it, and a room with
 * nothing left in it goes too, so an empty one starts again from the beginning.
 */
export async function removeMessage(id: string): Promise<void> {
  await prisma.$transaction(async (tx) => {
    const m = await tx.chatMessage.findUnique({ where: { id }, select: { roomId: true, cardId: true, kind: true } });
    if (!m) return;
    await tx.$queryRaw`SELECT id FROM "ChatRoom" WHERE id = ${m.roomId} FOR UPDATE`;
    await tx.chatMessage.deleteMany({ where: { id } });
    // The place stays while someone's "sent" line for it does. "Wants to go" and "picked a day" can't carry it alone.
    if (m.kind === "place" && m.cardId && !(await tx.chatMessage.count({ where: { cardId: m.cardId, kind: "place" } }))) {
      await tx.chatPlace.deleteMany({ where: { id: m.cardId } });
    }
    if (await tx.chatMessage.count({ where: { roomId: m.roomId } })) await tx.chatRoom.update({ where: { id: m.roomId }, data: { rev: { increment: 1 } } });
    else await tx.chatRoom.delete({ where: { id: m.roomId } });
  });
}

/** The number on the app icon: chats with something unread, and friend requests waiting. The app counts it the same way. */
export async function waitingFor(userId: string): Promise<number> {
  const [asks, seats, muted] = await Promise.all([
    prisma.friendship.count({ where: { addresseeId: userId, status: "pending" } }),
    prisma.chatSeat.findMany({ where: { userId }, select: { roomId: true, readAt: true, room: { select: { seats: { select: { userId: true } } } } } }),
    prisma.friendMute.findMany({ where: { userId }, select: { mutedId: true } }),
  ]);
  const quiet = new Set(muted.map((m) => m.mutedId));
  const loud = seats.filter((s) => !s.room.seats.some((o) => o.userId !== userId && quiet.has(o.userId)));
  const unread = await Promise.all(loud.map((s) =>
    prisma.chatMessage.findFirst({ where: { roomId: s.roomId, userId: { not: userId }, ...(s.readAt ? { createdAt: { gt: s.readAt } } : {}) }, select: { id: true } })));
  return asks + unread.filter(Boolean).length;
}
