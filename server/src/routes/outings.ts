import { Router, type Request } from "express";
import { z } from "zod";
import { Prisma } from "@prisma/client";
import { hasR2 } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { downloadUrl } from "../lib/r2.js";
import { blockedIds } from "../lib/social.js";
import { visitPlace } from "../lib/friendStats.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { pushToUser } from "../lib/push.js";
import { MAX_GUESTS, MAX_TAGGED, billSchema, checkBill, editedParts, outingAlert, stableJson, reconcileTags, sameOuting, sharedChanges, shares, type Bill, type SharedPart } from "../lib/outings.js";

/**
 * Shared visits: log a spot with friends and they're tagged. Each tagged friend gets one push, and the visit goes
 * into their Passport only once they add their own rating (PUT /visits/:clientKey with `outingId`). The place, the
 * day, who came, the photos and the bill are shared; ratings, ranks, vibes, dishes and notes stay each person's own.
 * Photos and the bill are only ever shown to people who joined. Mounted under /native.
 */
export const outingsRouter = Router();

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}

// Fresh tags (each one a push) per person per day: plenty for a busy week of dinners, useless for spamming.
const tagTries = slidingWindow(60, 24 * 3_600_000);

const tagSchema = z.object({
  friendIds: z.array(z.string().min(1).max(40)).max(40).default([]),
  guests: z.array(z.string().trim().min(1).max(60)).max(MAX_GUESTS).optional(),
  bill: billSchema.nullable().optional(),
  // Back to "Just mine": apps that leave nil fields out of the JSON send this instead of bill: null.
  clearBill: z.boolean().optional(),
});

type Person = { id: string; displayName: string | null; avatarAt: Date | null };
const person = (u: Person) => ({ id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null });
const personSelect = { id: true, displayName: true, avatarAt: true } as const;

async function friendIdsOf(userId: string): Promise<Set<string>> {
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
    select: { requesterId: true, addresseeId: true },
  });
  return new Set(rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)));
}

type PlaceJson = { key?: string; name?: string; lat?: number | null; lng?: number | null; applePlaceId?: string | null };
const placeOf = (o: { place: Prisma.JsonValue }) => (o.place ?? {}) as PlaceJson;

/** The viewer's own unlinked visit to the same place that day, so the app can offer to link it instead of logging twice. */
async function yourMatch(userId: string, o: { place: Prisma.JsonValue; visitDate: Date }): Promise<string | null> {
  const p = placeOf(o);
  const from = new Date(o.visitDate.getTime() - 36 * 3_600_000);
  const to = new Date(o.visitDate.getTime() + 36 * 3_600_000);
  const mine = await prisma.visitEntry.findMany({
    where: { userId, outingId: null, verdict: { not: null }, visitDate: { gte: from, lte: to } },
    select: { clientKey: true, customName: true, applePlaceId: true, lat: true, lng: true, visitDate: true },
    take: 20,
  });
  const hit = mine.find((v) => v.clientKey && sameOuting(
    { key: p.key ?? "", name: p.name ?? "", lat: p.lat, lng: p.lng, applePlaceId: p.applePlaceId, visitDate: o.visitDate },
    { key: v.applePlaceId ?? "", name: v.customName ?? "", lat: v.lat, lng: v.lng, applePlaceId: v.applePlaceId, visitDate: v.visitDate },
  ));
  return hit?.clientKey ?? null;
}

/**
 * Everything the viewer may see of one outing. Invited: the place, the day, who tagged them and who's in, so they can
 * say yes or no. Joined: also everyone's rating, photos and the bill. Anyone blocked either way is left out.
 */
async function outingView(outingId: string, viewerId: string) {
  const o = await prisma.outing.findUnique({
    where: { id: outingId },
    include: { members: { include: { user: { select: personSelect } } } },
  });
  const mine = o?.members.find((m) => m.userId === viewerId);
  if (!o || !mine || (mine.status !== "invited" && mine.status !== "joined")) return null;
  const blocked = await blockedIds(viewerId);
  const shown = o.members.filter((m) => (m.status === "invited" || m.status === "joined") && !blocked.has(m.userId));
  const joined = mine.status === "joined";

  // Each joined person's own visit: their rating, and (for people in it) their photos.
  const visits = joined
    ? await prisma.visitEntry.findMany({
        where: { outingId: o.id, userId: { in: shown.filter((m) => m.status === "joined").map((m) => m.userId) } },
        select: { id: true, userId: true, clientKey: true, verdict: true },
      })
    : [];
  const withPhotos = visits.filter((v) => v.clientKey).map((v) => ({ userId: v.userId, visitClientKey: v.clientKey! }));
  const media = joined && hasR2 && withPhotos.length
    ? await prisma.cloudPhoto.findMany({
        where: { uploaded: true, OR: withPhotos },
        orderBy: [{ position: "asc" }, { createdAt: "asc" }],
        take: 60,
      })
    : [];
  const bill = joined && o.bill ? (o.bill as unknown as Bill) : null;
  const split = bill ? shares(bill) : null;
  const editor = o.editedById ? o.members.find((m) => m.userId === o.editedById)?.user : null;
  const inviter = mine.invitedById ? o.members.find((m) => m.userId === mine.invitedById)?.user : null;

  return {
    id: o.id,
    place: o.place,
    visitDate: o.visitDate,
    moment: o.moment,
    guests: o.guests,
    you: { status: mine.status, clientKey: mine.visitClientKey },
    invitedBy: inviter && !blocked.has(inviter.id) ? person(inviter) : null,
    people: shown.filter((m) => m.userId !== viewerId).map((m) => {
      const v = visits.find((x) => x.userId === m.userId);
      return {
        ...person(m.user),
        status: m.status,
        ...(joined && v ? { visitId: v.id, verdict: v.verdict } : {}),
      };
    }),
    ...(joined ? {
      media: await Promise.all(media.map(async (p) => ({
        id: p.id, userId: p.userId, kind: p.contentType.startsWith("video/") ? "video" : "photo", contentType: p.contentType,
        url: await downloadUrl(p.objectKey), mine: p.userId === viewerId,
      }))),
      bill,
      shares: split,
      yourShare: split?.find((s) => s.userId === viewerId)?.amount ?? null,
    } : {
      yourMatch: await yourMatch(viewerId, o),
    }),
    edited: o.editedAt && editor && !blocked.has(editor.id) ? { by: person(editor), at: o.editedAt, what: editedParts(o.editedWhat) } : null,
    updatedAt: o.updatedAt,
  };
}

/**
 * Tag friends on one of your visits, and set or change the bill. Idempotent, keyed by the visit, so the app can
 * replay it after being offline. Send everyone who should be tagged: the people already in it stay even if they
 * aren't your friends; new people must be. Anyone who joined can do this, not only whoever logged it first.
 */
outingsRouter.put("/outings/by-visit/:clientKey", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const clientKey = z.string().min(6).max(80).safeParse(req.params.clientKey);
  const body = tagSchema.safeParse(req.body);
  if (!clientKey.success || !body.success) return res.status(400).json({ error: "Check who was there and the bill." });
  const { friendIds, guests } = body.data;
  const bill = body.data.clearBill ? null : body.data.bill;
  if (bill) {
    const why = checkBill(bill);
    if (why) return res.status(400).json({ error: why });
  }
  const visit = await prisma.visitEntry.findFirst({ where: { userId, clientKey: clientKey.data, verdict: { not: null } } });
  if (!visit) return res.status(404).json({ error: "Save the visit first." });

  let outingId = visit.outingId;
  if (outingId) {
    const member = await prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } } });
    if (member?.status !== "joined") outingId = null;
  }
  if (!outingId) {
    if (friendIds.length === 0 && !bill) return res.json({ outing: null });
    const created = await prisma.outing.create({
      data: {
        creatorId: userId,
        place: visitPlace(visit) as Prisma.InputJsonValue,
        visitDate: visit.visitDate,
        moment: visit.moment,
        guests: guests ?? [],
        ...(bill ? { bill: bill as unknown as Prisma.InputJsonValue } : {}),
        members: { create: { userId, status: "joined", visitClientKey: visit.clientKey } },
      },
    });
    outingId = created.id;
    await prisma.visitEntry.update({ where: { id: visit.id }, data: { outingId } });
  }

  // Who's in now, and who the editor wants.
  const [members, friends, blocked] = await Promise.all([
    prisma.outingMember.findMany({ where: { outingId }, select: { userId: true, status: true } }),
    friendIdsOf(userId),
    blockedIds(userId),
  ]);
  const inIt = new Set(members.map((m) => m.userId));
  const allowed = friendIds.filter((id) => inIt.has(id) || (friends.has(id) && !blocked.has(id)));
  const { add, remove } = reconcileTags(members, allowed, userId);
  if (remove.length) await prisma.outingMember.deleteMany({ where: { outingId, userId: { in: remove }, status: "invited" } });
  if (add.length) await prisma.outingMember.createMany({ data: add.map((id) => ({ outingId: outingId!, userId: id, invitedById: userId })), skipDuplicates: true });

  // Only real changes count as an edit (the app replays this after every save).
  const now = await prisma.outing.findUnique({ where: { id: outingId }, select: { bill: true, guests: true } });
  const what: SharedPart[] = [];
  if (bill !== undefined && stableJson(bill) !== stableJson(now?.bill)) what.push("bill");
  if ((guests !== undefined && stableJson(guests) !== stableJson(now?.guests ?? [])) || add.length || remove.length) what.push("who");
  if (what.length) {
    await prisma.outing.update({
      where: { id: outingId },
      data: {
        ...(guests !== undefined ? { guests } : {}),
        ...(bill !== undefined ? { bill: bill === null ? Prisma.DbNull : (bill as unknown as Prisma.InputJsonValue) } : {}),
        editedById: userId,
        editedAt: new Date(),
        editedWhat: what.join(","),
      },
    });
  }

  res.json({ outing: await outingView(outingId, userId) });

  // One push per new tag, after answering. Fire and forget.
  if (add.length) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    const alert = outingAlert(from?.displayName, visit.customName ?? "");
    for (const id of add) {
      if (!tagTries.take(userId)) break;
      pushToUser(id, alert, { thread: "outings", kind: "outing", collapseId: `outing-${outingId}`, data: { outingId: outingId! } })
        .catch(() => undefined);
    }
  }
});

/** Waiting for you (tagged, not rated yet), and the shared visits you're in. */
outingsRouter.get("/outings", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const rows = await prisma.outingMember.findMany({
    where: { userId, status: { in: ["invited", "joined"] } },
    orderBy: { createdAt: "desc" },
    take: 60,
    select: { outingId: true, status: true },
  });
  const views = (await Promise.all(rows.map((r) => outingView(r.outingId, userId)))).filter((v): v is NonNullable<typeof v> => v !== null);
  // A tag from someone you've since blocked is dropped.
  res.json({
    invites: views.filter((v) => v.you.status === "invited" && v.invitedBy),
    outings: views.filter((v) => v.you.status === "joined"),
  });
});

outingsRouter.get("/outings/:id", requireAuth, async (req, res) => {
  const view = await outingView(String(req.params.id), me(req).userId);
  if (!view) return res.status(404).json({ error: "That shared visit isn't there any more." });
  res.json({ outing: view });
});

/** "Wasn't me" or "not now": the tag goes, and nobody tags them on this one again. */
outingsRouter.post("/outings/:id/decline", requireAuth, async (req, res) => {
  await prisma.outingMember.updateMany({ where: { outingId: String(req.params.id), userId: me(req).userId, status: "invited" }, data: { status: "declined" } });
  res.status(204).end();
});

/**
 * Called from PUT /visits/:clientKey when the app sends `outingId`: a tagged person saving their own rating joins.
 * Returns the outing id the visit ends up linked to (null when they aren't in it).
 */
export async function joinOuting(userId: string, outingId: string, visit: { id: string; clientKey: string | null }): Promise<string | null> {
  const [member, outing] = await Promise.all([
    prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } } }),
    prisma.outing.findUnique({ where: { id: outingId }, select: { place: true, visitDate: true, moment: true } }),
  ]);
  if (!member || !outing || member.status === "declined") return null;
  // Same place, same day as everyone else (a visit they'd logged themselves may say the day after, or another outlet name).
  const p = (outing.place ?? {}) as Record<string, unknown>;
  const str = (k: string) => (typeof p[k] === "string" ? (p[k] as string) : null);
  const num = (k: string) => (typeof p[k] === "number" ? (p[k] as number) : null);
  const kind = str("experience");
  await prisma.$transaction([
    prisma.outingMember.update({ where: { outingId_userId: { outingId, userId } }, data: { status: "joined", visitClientKey: visit.clientKey } }),
    prisma.visitEntry.update({
      where: { id: visit.id },
      data: {
        outingId,
        visitDate: outing.visitDate,
        moment: outing.moment,
        ...(str("name") ? { customName: str("name") } : {}),
        ...(kind === "restaurant" || kind === "coffee" || kind === "bar" ? { customCategory: kind } : {}),
        customCuisine: str("cuisine"),
        customArea: str("area"),
        city: str("city"),
        country: str("country"),
        lat: num("lat"),
        lng: num("lng"),
        applePlaceId: str("applePlaceId") ?? str("key"),
      },
    }),
  ]);
  return outingId;
}

/** Your visit leaves a shared visit (you deleted it, or unlinked it). The others keep theirs; an empty one goes. */
export async function leaveOuting(userId: string, outingId: string) {
  await prisma.outingMember.updateMany({ where: { outingId, userId }, data: { status: "left", visitClientKey: null } });
  await dropIfEmpty([outingId]);
}

/** Outings nobody's in any more. */
export async function dropIfEmpty(outingIds: string[]) {
  if (outingIds.length === 0) return;
  await prisma.outing.deleteMany({ where: { id: { in: outingIds }, members: { none: { status: "joined" } } } });
}

/**
 * Someone in it changed a shared part on their own visit (the place, the day, the time of day): everyone's record
 * follows, last edit wins, and the app says who changed it. No push.
 */
export async function spreadShared(userId: string, visit: Prisma.VisitEntryGetPayload<object>, what: SharedPart[] = []) {
  if (!visit.outingId) return;
  const place = visitPlace(visit);
  await prisma.$transaction([
    prisma.outing.update({
      where: { id: visit.outingId },
      data: {
        place: place as Prisma.InputJsonValue, visitDate: visit.visitDate, moment: visit.moment,
        editedById: userId, editedAt: new Date(), editedWhat: what.join(",") || null,
      },
    }),
    prisma.visitEntry.updateMany({
      where: { outingId: visit.outingId, id: { not: visit.id } },
      data: {
        visitDate: visit.visitDate,
        moment: visit.moment,
        customName: visit.customName,
        customCategory: visit.customCategory,
        customCuisine: visit.customCuisine,
        customArea: visit.customArea,
        city: visit.city,
        country: visit.country,
        lat: visit.lat,
        lng: visit.lng,
        applePlaceId: visit.applePlaceId,
      },
    }),
  ]);
}

export { MAX_TAGGED, sharedChanges };
