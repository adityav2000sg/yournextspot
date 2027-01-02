import type { ContentReport, Prisma } from "@prisma/client";
import { hasR2 } from "../env.js";
import { prisma } from "../prisma.js";
import { tellBack } from "./moderation.js";
import { copyObject, removeObjects } from "./r2.js";

/**
 * Things an editor has dealt with that mustn't be lost yet.
 *
 * Taken down (police: false): the row as it was, for 30 days, so it can go back when somebody objects and is right. It goes
 * with the account.
 * For the police (police: true): the row, whose it was, and copies of its photos, for a year, even if the account is
 * deleted. The UK wants a year after a report of child abuse to its police (SI 2026/268); the UAE names no time.
 */
const DAYS = { down: 30, police: 365 };
/** How much of a chat goes with one message from it: without what was said around it, it may mean nothing. */
const AROUND = 25;
/** And with a whole crew. */
const CREW_CHAT = 300;

type Report = Pick<ContentReport, "id" | "reason" | "messageId" | "commentId" | "visitId" | "reportedUserId" | "crewId">;
type Kind = "visit" | "comment" | "message" | "user" | "crew";
const plain = (o: unknown) => JSON.parse(JSON.stringify(o)) as Prisma.InputJsonObject;

async function whose(userId: string | null) {
  if (!userId) return null;
  return prisma.user.findUnique({ where: { id: userId }, select: { id: true, email: true, displayName: true, username: true, createdAt: true, appleSub: true, googleSub: true } });
}

/** Null when it's already gone. */
export async function keep(r: Report, police: boolean, now = new Date()): Promise<{ photos: number; missed: number } | null> {
  let kind: Kind, thingId: string, ownerId: string | null, data: Record<string, unknown>, photos: { objectKey: string }[] = [];
  if (r.crewId) {
    // Taken down, a crew is gone with everything in it: there's no putting that back. For the police: who's in it, its links, and the latest of its chat.
    const c = police ? await prisma.crew.findUnique({ where: { id: r.crewId }, include: { members: { select: { userId: true, createdAt: true } }, links: true, chat: { include: { seats: { select: { userId: true, joinedAt: true } }, messages: {
      orderBy: { createdAt: "desc" }, take: CREW_CHAT, select: { id: true, userId: true, kind: true, text: true, createdAt: true, editedAt: true, card: { select: { place: true, link: true } }, trip: { select: { trip: true } } },
    } } } } }) : null;
    if (!c) return null;
    const { members, links, chat, ...row } = c;
    const ids = new Set([...members.map((m) => m.userId), ...(chat?.messages ?? []).map((m) => m.userId)]);
    kind = "crew"; thingId = c.id; ownerId = null;
    data = { row, members, links, chat: chat?.messages.reverse() ?? [], seats: chat?.seats ?? [], people: await Promise.all([...ids].map(whose)) };
  } else if (r.messageId) {
    const m = await prisma.chatMessage.findUnique({ where: { id: r.messageId }, include: { card: true } });
    if (!m) return null;
    const { card, ...row } = m;
    kind = "message"; thingId = m.id; ownerId = m.userId; data = { row };
    if (police) {
      const near = (cmp: "lte" | "gt") => prisma.chatMessage.findMany({
        where: { roomId: m.roomId, createdAt: { [cmp]: m.createdAt } }, orderBy: { createdAt: cmp === "lte" ? "desc" : "asc" }, take: AROUND,
        select: { id: true, userId: true, kind: true, text: true, createdAt: true, editedAt: true, card: { select: { place: true, link: true } }, trip: { select: { trip: true } }, vote: { select: { options: true } } },
      });
      const [before, after, seats] = await Promise.all([near("lte"), near("gt"), prisma.chatSeat.findMany({ where: { roomId: m.roomId }, select: { userId: true } })]);
      data = { row, card, chat: [...before.reverse(), ...after], people: await Promise.all(seats.map((s) => whose(s.userId))) };
    }
  } else if (r.commentId) {
    const c = await prisma.visitComment.findUnique({ where: { id: r.commentId } });
    if (!c) return null;
    kind = "comment"; thingId = c.id; ownerId = c.userId; data = { row: c };
  } else if (r.visitId) {
    const v = await prisma.visitEntry.findUnique({ where: { id: r.visitId }, include: { comments: police } });
    if (!v) return null;
    const { comments, ...row } = v;
    kind = "visit"; thingId = v.id; ownerId = v.userId; data = { row, ...(police ? { comments } : {}) };
    if (police && v.clientKey) photos = await prisma.cloudPhoto.findMany({ where: { userId: v.userId, visitClientKey: v.clientKey, uploaded: true }, select: { objectKey: true } });
  } else {
    // Taking down a person is a ban: there's nothing to put back.
    if (!police || !r.reportedUserId) return null;
    kind = "user"; thingId = r.reportedUserId; ownerId = r.reportedUserId; data = {};
  }
  const owner = await whose(ownerId);
  if (kind === "user" && !owner) return null;
  if (police) {
    data.owner = owner;
    data.reports = await prisma.contentReport.findMany({
      where: kind === "crew" ? { crewId: thingId } : kind === "message" ? { messageId: thingId } : kind === "comment" ? { commentId: thingId } : kind === "visit" ? { visitId: thingId, commentId: null } : { reportedUserId: thingId },
      select: { id: true, reason: true, details: true, commentText: true, reporterId: true, createdAt: true },
    });
  }
  // The same thing kept twice is one: the newer copy replaces the older.
  const old = await prisma.keptThing.findMany({ where: { kind, thingId, police }, select: { id: true, photoKeys: true } });
  const made = await prisma.keptThing.create({
    data: { police, kind, thingId, ownerId, reportId: r.id, reason: r.reason, data: plain(data), createdAt: now, until: new Date(now.getTime() + (police ? DAYS.police : DAYS.down) * 86_400_000) },
  });
  const copies: string[] = [];
  if (hasR2) for (const p of photos) {
    const to = `kept/${made.id}/${p.objectKey.split("/").pop()}`;
    if (await copyObject(p.objectKey, to)) copies.push(to);
  }
  if (copies.length) await prisma.keptThing.update({ where: { id: made.id }, data: { photoKeys: copies } });
  // A copy that couldn't be made this time may be in the older one: that one stays.
  if (copies.length === photos.length && old.length) {
    await prisma.keptThing.deleteMany({ where: { id: { in: old.map((o) => o.id) } } });
    await removeObjects(old.flatMap((o) => o.photoKeys));
  }
  return { photos: copies.length, missed: photos.length - copies.length };
}

type Data = { row?: Record<string, unknown>; owner?: { displayName?: string | null; username?: string | null } | null };

export async function keptList() {
  const rows = await prisma.keptThing.findMany({ orderBy: { createdAt: "desc" }, take: 200 });
  const people = new Map((await prisma.user.findMany({ where: { id: { in: rows.map((r) => r.ownerId).filter((x): x is string => !!x) } }, select: { id: true, displayName: true, username: true } })).map((u) => [u.id, u]));
  return rows.map((k) => {
    const d = k.data as Data, who = (k.ownerId && people.get(k.ownerId)) || d.owner;
    const words = k.kind === "crew" ? d.row?.name : k.kind === "visit" ? d.row?.customName : d.row?.text;
    return {
      id: k.id, police: k.police, kind: k.kind, reason: k.reason,
      who: who?.displayName ?? "Someone", username: who?.username ?? null, gone: !(k.ownerId && people.has(k.ownerId)),
      words: typeof words === "string" ? words.slice(0, 200) : null, photos: k.photoKeys.length,
      createdAt: k.createdAt, until: k.until,
    };
  });
}

/** Puts back what was taken down, with its old id. Its likes and comments went with it and don't come back. */
export async function putBack(id: string): Promise<"back" | "gone" | "none"> {
  const k = await prisma.keptThing.findUnique({ where: { id } });
  if (!k || k.police) return "none";
  const row: Record<string, unknown> = { ...(k.data as Data).row };
  if (row.answers === null) delete row.answers;   // a JSON column won't take a plain null; left out is the same
  try {
    await prisma.$transaction(async (tx) => {
      if (k.kind === "visit") {
        if (row.outingId && !(await tx.outing.count({ where: { id: String(row.outingId) } }))) delete row.outingId;
        await tx.visitEntry.create({ data: row as unknown as Prisma.VisitEntryUncheckedCreateInput });
      } else if (k.kind === "comment") {
        await tx.visitComment.create({ data: row as unknown as Prisma.VisitCommentUncheckedCreateInput });
      } else {
        if (row.cardId && !(await tx.chatPlace.count({ where: { id: String(row.cardId) } }))) {
          if (!row.text) throw new Error("the place it sent is gone");
          delete row.cardId;
        }
        // A vote or a trip goes for good with the message that sent it.
        if (row.voteId || row.tripId) throw new Error("what it sent is gone");
        await tx.chatMessage.create({ data: row as unknown as Prisma.ChatMessageUncheckedCreateInput });
        await tx.chatRoom.update({ where: { id: String(row.roomId) }, data: { rev: { increment: 1 } } });
      }
      // Cleared: the reports that took it down can't hide it again.
      const about = k.kind === "message" ? { messageId: k.thingId } : k.kind === "comment" ? { commentId: k.thingId } : { id: k.reportId };
      await tx.contentReport.updateMany({ where: about, data: { status: "dismissed", ...(k.kind === "visit" ? { visitId: k.thingId } : {}) } });
      await tx.keptThing.delete({ where: { id } });
    });
  } catch (e) {
    console.warn("[kept] couldn't put back:", (e as Error).message.split("\n").pop());
    return "gone";
  }
  const name = k.kind === "visit" ? String(row.customName ?? "").trim() || "a spot" : String(row.text ?? "");
  await tellBack(k.ownerId, name);
  return "back";
}

/** The police are done with it, or the year is over. Its reports open again: somebody still decides what happens to it. */
export async function letGo(id: string): Promise<boolean> {
  const k = await prisma.keptThing.findUnique({ where: { id } });
  if (!k?.police) return false;
  await prisma.keptThing.deleteMany({ where: { id } });
  await removeObjects(k.photoKeys);
  await prisma.contentReport.updateMany({
    where: { status: "held", ...(k.kind === "crew" ? { crewId: k.thingId } : k.kind === "message" ? { messageId: k.thingId } : k.kind === "comment" ? { commentId: k.thingId } : k.kind === "visit" ? { visitId: k.thingId, commentId: null } : { reportedUserId: k.thingId, visitId: null, commentId: null, messageId: null }) },
    data: { status: "open" },
  });
  // Deleted since, so their report no longer says what it was about: that one is finished.
  const ids = ((k.data as { reports?: { id: string }[] }).reports ?? []).map((r) => r.id);
  await prisma.contentReport.updateMany({ where: { id: { in: ids }, status: "held" }, data: { status: "actioned" } });
  return true;
}

export async function pruneKept(now = new Date()): Promise<number> {
  const over = await prisma.keptThing.findMany({ where: { until: { lt: now } }, select: { id: true, police: true } });
  for (const k of over) { if (k.police) await letGo(k.id); else await prisma.keptThing.deleteMany({ where: { id: k.id } }); }
  return over.length;
}

/** Somebody is deleting their account: what was taken down goes with it. What's for the police doesn't. */
export async function forgetTakenDown(userId: string) {
  await prisma.keptThing.deleteMany({ where: { ownerId: userId, police: false } });
}
