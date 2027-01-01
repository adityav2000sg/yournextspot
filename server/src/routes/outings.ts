import { NOT_REPORTED } from "../lib/moderation.js";
import crypto from "node:crypto";
import { Router, type Request } from "express";
import { z } from "zod";
import { Prisma } from "@prisma/client";
import { env, hasR2 } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { canClean } from "../lib/cleanMedia.js";
import { photosSeen, type Closeness } from "../lib/follows.js";
import { mask } from "../lib/mask.js";
import { downloadUrl, readRange } from "../lib/r2.js";
import { befriend, blockedIds } from "../lib/social.js";
import { visitDishes } from "../lib/dishes.js";
import { visitPlace } from "../lib/friendStats.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { creditInvite, invitedCountOf } from "../lib/invites.js";
import { pushFriendEvent, pushToUser } from "../lib/push.js";
import { firstOf, pushText, type Lang } from "../lib/pushText.js";
import { billTab, stillOwed } from "../lib/tabData.js";
import { answerWho, whoQuestions, createOuting, giveNameBack, offerShared, seatGuest } from "../lib/waitingNames.js";
import { MAX_GUESTS, MAX_TAGGED, billSchema, guestLinkExpired, checkBill, claimShares, editedParts, friendForName, guestsBesides, isPastVisit, keepGuests, nameShares, outingAlert, stableJson, reconcileTags, sameOuting, sharedChanges, shares, spreadPatch, type Bill, type SharedPart } from "../lib/outings.js";

/**
 * Shared visits: log a spot with friends and they're tagged. Each tagged friend gets one push, and the visit goes
 * into their Passport only once they add their own rating (PUT /visits/:clientKey with `outingId`). The place, the
 * day, who came and the bill are shared. Everyone rates it for themselves, and everyone on it sees everyone's rating,
 * photos, dishes, vibes and notes (Boss, 1 Jan 2027: "It's like communal"): whoever was asked and hasn't answered yet sees the photos, the
 * dishes and the bill, and what people thought once they've said it themselves. That goes for visits saved by an app that says so on its
 * form (VisitEntry.openTable). From older apps, photos only reach who sees them elsewhere. Mounted under /native.
 */
export const outingsRouter = Router();

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}

// Fresh tags (each one a push) per person per day: plenty for a busy week of dinners, useless for spamming.
const tagTries = slidingWindow(60, 24 * 3_600_000, "outings.tagTries");
// Linking past visits after the fact: one push per friend per day however many you link ("Priya linked past visits
// with you"); the rest wait quietly in their Waiting on you.
const pastPushes = slidingWindow(1, 24 * 3_600_000, "outings.pastPushes");

const tagSchema = z.object({
  friendIds: z.array(z.string().min(1).max(40)).max(40).default([]),
  guests: z.array(z.string().trim().min(1).max(60)).max(MAX_GUESTS).optional(),
  bill: billSchema.nullable().optional(),
  // The bill comes off: apps that leave nil fields out of the JSON send this instead of bill: null.
  clearBill: z.boolean().optional(),
  // From 1.3.6: there was no bill on it when this one was typed. If there is one by now, that one stays: whoever sent
  // this never saw it.
  newBill: z.boolean().optional(),
  // From 1.3.6: who was taken off, by id and by typed name. Sent (even empty), only they go, and anyone else the app
  // left out stays: a phone just signed in doesn't know who was tagged before, and used to throw them off.
  takenOff: z.array(z.string().min(1).max(40)).max(80).optional(),
  namesOff: z.array(z.string().max(60)).max(80).optional(),
});

type Person = { id: string; displayName: string | null; avatarAt: Date | null };
const person = (u: Person) => ({ id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null });
const personSelect = { id: true, displayName: true, avatarAt: true } as const;

/** The same split, whatever order its people are in. */
function sameBill(a: Bill, b: Bill): boolean {
  const flat = (x: Bill) => stableJson({ ...x, parts: x.parts.map((p) => stableJson(p)).sort() });
  return flat(a) === flat(b);
}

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
 * Everything the viewer may see of one outing. Invited: the place, the day, who tagged them and who's in, and from visits
 * open to the table their photos, dishes and bill. Said yes: the bill either way. Joined: also everyone's rating, vibes
 * and notes, and from visits that aren't open the photos of whoever shows you theirs (photosSeen). Anyone blocked either
 * way is left out.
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

  // Each joined person's own visit. Not joined yourself yet: only the ones open to the whole table.
  const visits = await prisma.visitEntry.findMany({
    where: { outingId: o.id, userId: { in: shown.filter((m) => m.status === "joined").map((m) => m.userId) }, justMe: false, user: { bannedAt: null }, ...(joined ? {} : { openTable: true }), AND: [{ OR: [{ userId: viewerId }, NOT_REPORTED] }] },
    select: { id: true, userId: true, clientKey: true, verdict: true, openTable: true, answers: true, note: true, vibes: true },
  });
  const seen = hasR2 && visits.length ? await photosSeen(viewerId, visits.map((v) => v.userId)) : new Map<string, Closeness>();
  // Open to the table: theirs are here for everyone, however you know each other.
  if (hasR2) for (const v of visits) if (v.openTable && !seen.has(v.userId)) seen.set(v.userId, "anyone");
  const withPhotos = visits.filter((v) => v.clientKey && seen.has(v.userId)).map((v) => ({ userId: v.userId, visitClientKey: v.clientKey! }));
  let media = withPhotos.length
    ? await prisma.cloudPhoto.findMany({
        where: { uploaded: true, OR: withPhotos },
        orderBy: [{ position: "asc" }, { createdAt: "asc" }],
        take: 60,
      })
    : [];
  // A file can say where and when it was taken: anyone but a friend gets it from us, cleaned, as on that person's page.
  const close = (id: string) => id === viewerId || seen.get(id) === "friend";
  const fit = await Promise.all(media.map((p) => close(p.userId) || canClean(p, readRange)));
  media = media.filter((_, i) => fit[i]);
  // Who a typed-in name turned out to be, so the app puts them in its place ("Zed" opened the link: it's Cleo).
  const claimed = joined
    ? await prisma.outingGuest.findMany({ where: { outingId: o.id, claimedById: { not: null } }, select: { name: true, claimedById: true } })
    : [];
  // Rated on the web page while it still took ratings (until 30 Dec 2026): still a name here until they join.
  const links = await prisma.outingGuest.findMany({ where: { outingId: o.id, verdict: { not: null } }, select: { name: true, verdict: true, claimedById: true } });
  // Someone who said no isn't at the table: a name they gave back is a name again.
  const guests = guestsBesides(o.guests, o.members.filter((m) => m.status === "invited" || m.status === "joined").map((m) => m.user));
  const atTable = new Set(guests.map(lower));
  const guestVerdicts = links.filter((l) => !l.claimedById && atTable.has(lower(l.name)))
    .map((l) => ({ name: guests.find((g) => lower(g) === lower(l.name))!, verdict: l.verdict! }));
  const yourVerdict = links.find((l) => l.claimedById === viewerId)?.verdict;
  // Said yes, not rated yet: the bill too, or the form opens empty and theirs is typed over the one that's there.
  const openBill = visits.some((v) => v.openTable && v.userId === (mine.invitedById ?? o.creatorId));
  const bill = (joined || mine.acceptedAt || openBill) && o.bill ? nameShares(o.bill as unknown as Bill, shown.map((m) => m.user)) : null;
  const amounts = bill ? shares(bill, (o.place as { country?: string | null } | null)?.country) : null;
  // Someone who has since taken it off their own phone keeps their name on the bill.
  const split = amounts?.map((s) => {
    const m = s.userId && !shown.some((x) => x.userId === s.userId) && !blocked.has(s.userId) ? o.members.find((x) => x.userId === s.userId) : null;
    const called = m?.user.displayName?.trim().split(/\s+/)[0];
    return called ? { ...s, name: called } : s;
  }) ?? null;
  const editor = o.editedById ? o.members.find((m) => m.userId === o.editedById)?.user : null;
  const inviter = mine.invitedById ? o.members.find((m) => m.userId === mine.invitedById)?.user : null;

  return {
    id: o.id,
    place: o.place,
    visitDate: o.visitDate,
    moment: o.moment,
    // Anyone at the table by account isn't listed again as a typed-in name (you included).
    guests,
    // What you tapped in the browser before you had Chili, for the app to start from.
    ...(yourVerdict ? { yourVerdict } : {}),
    ...(joined && guestVerdicts.length ? { guestVerdicts } : {}),
    you: { status: mine.status, clientKey: mine.visitClientKey, accepted: mine.status === "joined" || mine.acceptedAt !== null },
    invitedBy: inviter && !blocked.has(inviter.id) ? person(inviter) : null,
    people: shown.filter((m) => m.userId !== viewerId).map((m) => {
      const v = visits.find((x) => x.userId === m.userId);
      const was = claimed.find((l) => l.claimedById === m.userId)?.name;
      return {
        ...person(m.user),
        status: m.status,
        // In or not, never what they said, until you've said yours.
        rated: m.status === "joined",
        // The id comes along whenever something of theirs shows, so it can be reported.
        ...(v ? { visitId: v.id } : {}), ...(joined && v ? { verdict: v.verdict } : {}),
        // The dishes show before you've answered. Notes and vibes say what they thought, so they come with the ratings.
        ...(v?.openTable ? { ...visitDishes((v.answers ?? {}) as Record<string, unknown>), ...(joined ? { note: v.note, vibes: v.vibes } : {}) } : {}),
        ...(was ? { was } : {}),
      };
    }),
    ...(joined || visits.length ? {
      media: await Promise.all(media.map(async (p) => ({
        id: p.id, userId: p.userId, kind: p.contentType.startsWith("video/") ? "video" : "photo", contentType: p.contentType,
        url: close(p.userId) ? await downloadUrl(p.objectKey)
          : `/api/native/people/${p.userId}/visits/${mask(visits.find((v) => v.userId === p.userId)!.id)}/media/${mask(p.id)}`,
        mine: p.userId === viewerId,
      }))),
    } : {}),
    ...(joined ? {} : { yourMatch: await yourMatch(viewerId, o) }),
    ...(joined || bill ? {
      bill,
      shares: split,
      yourShare: split?.find((s) => s.userId === viewerId)?.amount ?? null,
      ...(bill && split ? await billTab(o, bill) : {}),
    } : {}),
    // Not what changed before you were tagged: you never saw it any other way.
    edited: o.editedAt && o.editedAt > mine.createdAt && editor && !blocked.has(editor.id) ? { by: person(editor), at: o.editedAt, what: editedParts(o.editedWhat) } : null,
    updatedAt: o.updatedAt,
  };
}

const lower = (s: string) => s.trim().toLowerCase();

/**
 * Tag friends on one of your visits, and set or change the bill. Idempotent, keyed by the visit, so the app can
 * replay it after being offline. Send everyone who should be tagged, and `takenOff`/`namesOff` for who was taken off (older apps
 * leave those out, and anyone they don't list goes): the people already in it stay even if they
 * aren't your friends; new people must be. Anyone who joined can do this, not only whoever logged it first.
 */
outingsRouter.put("/outings/by-visit/:clientKey", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const clientKey = z.string().min(6).max(80).safeParse(req.params.clientKey);
  const body = tagSchema.safeParse(req.body);
  if (!clientKey.success || !body.success) return res.status(400).json({ error: "Check who was there and the bill." });
  const { friendIds, takenOff, namesOff } = body.data;
  let guests = body.data.guests;
  let bill = body.data.clearBill ? null : body.data.bill;
  if (bill) {
    const why = checkBill(bill);
    if (why) return res.status(400).json({ error: why });
  }
  const visit = await prisma.visitEntry.findFirst({ where: { userId, clientKey: clientKey.data, verdict: { not: null } } });
  if (!visit) return res.status(404).json({ error: "Save the visit first." });
  if (visit.justMe) return res.status(409).json({ error: "This visit is just for you. Turn off Just me to tag friends." });

  let outingId = visit.outingId;
  if (outingId) {
    const member = await prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } } });
    if (member?.status !== "joined") outingId = null;
  }
  if (!outingId) {
    // Someone was sent a link to it while it was being logged: that's sharing it too.
    const sent = guests?.length ? await draftLinks(userId, clientKey.data, guests) : [];
    if (friendIds.length === 0 && !bill && !sent.length) return res.json({ outing: null });
    outingId = await createOuting(userId, visit, guests ?? [], bill ?? null);
  }
  if (guests && namesOff) {
    const there = (await prisma.outing.findUnique({ where: { id: outingId }, select: { guests: true } }))?.guests ?? [];
    guests = keepGuests(there, guests, namesOff);
  }
  if (guests?.length) await attachDrafts(userId, clientKey.data, outingId, guests);

  // Who's in now, and who the editor wants.
  const [members, friends, blocked, links] = await Promise.all([
    prisma.outingMember.findMany({ where: { outingId }, select: { userId: true, status: true } }),
    friendIdsOf(userId),
    blockedIds(userId),
    prisma.outingGuest.findMany({ where: { outingId }, select: { name: true, claimedById: true } }),
  ]);
  // A name that's since joined through its link is a person now: an app replaying its old guest list doesn't bring
  // the name back.
  const claimed = new Set(links.filter((l) => l.claimedById).map((l) => lower(l.name)));
  // Listed by name still, on an app that hasn't heard they joined: that's them staying, not being taken off.
  const byName = new Set((guests ?? []).map(lower));
  const stillHere = links.filter((l) => l.claimedById && byName.has(lower(l.name))).map((l) => l.claimedById!);
  if (guests) guests = guests.filter((g) => !claimed.has(lower(g)));
  // Same for their share of the bill: it stays theirs instead of going back to the typed name.
  if (bill) bill = claimShares(bill, links);
  const inIt = new Set(members.map((m) => m.userId));
  const allowed = [...new Set([...friendIds, ...stillHere])].filter((id) => inIt.has(id) || (friends.has(id) && !blocked.has(id)));
  const { add, remove } = reconcileTags(members, allowed, userId, takenOff);
  // A name that's someone at the table (a tagged friend's first name, or the editor's own) is that person, not a guest.
  if (guests) {
    const atTable = new Set([...members.map((m) => m.userId), ...add, userId].filter((id) => !remove.includes(id)));
    const gone = new Set(members.filter((m) => m.status === "declined" || m.status === "left").map((m) => m.userId));
    const people = await prisma.user.findMany({ where: { id: { in: [...atTable] } }, select: { id: true, displayName: true } });
    // A name given back by someone who said no is on the list already, and stays; a new one that's them doesn't come in.
    const had = new Set(((await prisma.outing.findUnique({ where: { id: outingId }, select: { guests: true } }))?.guests ?? []).map(lower));
    const besides = new Set(guestsBesides(guests, people).map(lower)), kept = new Set(guestsBesides(guests, people.filter((p) => !gone.has(p.id))).map(lower));
    guests = guestsBesides(guests, []).filter((g) => besides.has(lower(g)) || (had.has(lower(g)) && kept.has(lower(g))));
  }
  if (remove.length) await prisma.outingMember.deleteMany({ where: { outingId, userId: { in: remove }, status: "invited" } });
  // One moment for the tag and the edit it makes, so whoever's just been tagged isn't told about their own arrival.
  const at = new Date();
  if (add.length) await prisma.outingMember.createMany({ data: add.map((id) => ({ outingId: outingId!, userId: id, invitedById: userId, createdAt: at })), skipDuplicates: true });

  // Only real changes count as an edit (the app replays this after every save).
  const now = await prisma.outing.findUnique({ where: { id: outingId }, select: { bill: true, guests: true } });
  const billKept = Boolean(body.data.newBill && bill && now?.bill && stableJson(bill) !== stableJson(now.bill));
  if (billKept) bill = undefined;
  // An app before 1.3.6 (it sends no `takenOff`) sends its bill along with every edit, and never hears of a friend's
  // newer one. The very bill it sent last time isn't a change to the bill.
  const raw = body.data.clearBill ? undefined : body.data.bill;
  const last = raw ? (await prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } }, select: { sentBill: true } }))?.sentBill : null;
  const again = Boolean(raw && last && sameBill(last as unknown as Bill, raw));
  if (again && takenOff === undefined) bill = undefined;
  // Before 1.3.6 "Just mine" took the bill off for everybody, and a friend who'd rated it lost what they'd spent. It only
  // ever meant the sender's own amount, so with a friend in it the bill stays.
  if (body.data.clearBill && takenOff === undefined && members.some((m) => m.userId !== userId && m.status === "joined")) bill = undefined;
  const what: SharedPart[] = [];
  if (bill !== undefined && stableJson(bill) !== stableJson(now?.bill)) what.push("bill");
  if ((guests !== undefined && stableJson(guests) !== stableJson(now?.guests ?? [])) || add.length || remove.length) what.push("who");
  if (what.length) {
    await prisma.outing.update({
      where: { id: outingId },
      data: {
        ...(guests !== undefined ? { guests } : {}),
        ...(bill !== undefined ? { bill: bill === null ? Prisma.DbNull : (bill as unknown as Prisma.InputJsonValue) } : {}),
        // Only news to people who were already in it: a first tag isn't a change to anyone.
        ...(members.some((m) => m.userId !== userId) ? { editedById: userId, editedAt: at, editedWhat: what.join(",") } : {}),
      },
    });
  }

  // Taken off, then typed in again the same: that's a bill, not an old one sent along.
  if (bill === null) await prisma.outingMember.updateMany({ where: { outingId, userId }, data: { sentBill: Prisma.DbNull } });
  // Only once it's in: sent again because the first try failed, it still has to count.
  if (raw && !again) await prisma.outingMember.updateMany({ where: { outingId, userId }, data: { sentBill: raw as unknown as Prisma.InputJsonValue } });

  // A guest taken off the table loses their unused link.
  if (guests !== undefined) {
    const keep = new Set(guests.map(lower));
    const drop = links.filter((l) => !l.claimedById && !keep.has(lower(l.name))).map((l) => l.name);
    if (drop.length) await prisma.outingGuest.deleteMany({ where: { outingId, claimedById: null, name: { in: drop } } });
  }

  res.json({ outing: await outingView(outingId, userId), ...(billKept ? { billKept } : {}) });

  // One push per new tag, after answering. Fire and forget.
  if (add.length) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    const past = isPastVisit(visit.visitDate);
    const alert = (l: Lang) => past
      ? pushText.outingPast(firstOf(from?.displayName, l), l)
      : pushText.outing(firstOf(from?.displayName, l), visit.customName ?? "", l);
    const placeRow = { place: (await prisma.outing.findUnique({ where: { id: outingId }, select: { place: true } }))?.place ?? null, visitDate: visit.visitDate };
    for (const id of add) {
      if (past && !pastPushes.take(`${userId}>${id}`)) continue;
      if (!tagTries.take(userId)) break;
      // They'd already logged it themselves: one tap links theirs, nothing to rate again.
      const already = !past && (await yourMatch(id, placeRow).catch(() => null));
      const send = already ? (l: Lang) => pushText.outingAlready(firstOf(from?.displayName, l), visit.customName, l) : alert;
      pushToUser(id, send, { thread: "outings", kind: "outing", collapseId: `outing-${outingId}`, data: { outingId: outingId! }, from: userId })
        .catch(() => undefined);
    }
  }
});

/**
 * Past visits you could share with a friend, for linking them after the update: a friend you named on the visit
 * (the old "who with" names), or a friend who logged the same place within a day and a half. Only friends who share
 * their visits, never anyone blocked, and only your own visits that aren't shared yet. Tagging one is the usual
 * PUT /outings/by-visit/:clientKey; the friend can then link their own visit to it (`yourMatch`).
 */
outingsRouter.get("/outings/suggestions", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const [friendSet, blocked] = await Promise.all([friendIdsOf(userId), blockedIds(userId)]);
  const friends = await prisma.user.findMany({
    where: { id: { in: [...friendSet].filter((id) => !blocked.has(id)) } },
    select: { ...personSelect, shareVisits: true },
  });
  if (!friends.length) return res.json({ suggestions: [] });
  const mine = await prisma.visitEntry.findMany({
    where: { userId, outingId: null, verdict: { not: null }, clientKey: { not: null }, justMe: false },
    orderBy: { visitDate: "desc" },
    take: 400,
    select: { clientKey: true, customName: true, applePlaceId: true, lat: true, lng: true, visitDate: true, withNames: true },
  });
  if (!mine.length) return res.json({ suggestions: [] });
  const sharing = friends.filter((f) => f.shareVisits);
  const oldest = mine[mine.length - 1].visitDate, newest = mine[0].visitDate;
  const theirs = sharing.length ? await prisma.visitEntry.findMany({
    where: {
      userId: { in: sharing.map((f) => f.id) }, verdict: { not: null }, justMe: false,
      visitDate: { gte: new Date(oldest.getTime() - 36 * 3_600_000), lte: new Date(newest.getTime() + 36 * 3_600_000) },
    },
    select: { userId: true, customName: true, applePlaceId: true, lat: true, lng: true, visitDate: true, outing: { select: { members: { select: { userId: true } } } } },
    take: 5000,
  }) : [];
  const byId = new Map(friends.map((f) => [f.id, f]));
  const out: { clientKey: string; place: string; visitDate: Date; friends: (ReturnType<typeof person> & { why: "named" | "same-day" })[] }[] = [];
  for (const v of mine) {
    const found = new Map<string, "named" | "same-day">();
    for (const n of v.withNames) {
      const id = friendForName(n, friends);
      if (id) found.set(id, "named");
    }
    const here = { key: v.applePlaceId ?? "", name: v.customName ?? "", lat: v.lat, lng: v.lng, applePlaceId: v.applePlaceId, visitDate: v.visitDate };
    for (const t of theirs) {
      if (found.has(t.userId) || t.outing?.members.some((m) => m.userId === userId)) continue;
      if (sameOuting(here, { key: t.applePlaceId ?? "", name: t.customName ?? "", lat: t.lat, lng: t.lng, applePlaceId: t.applePlaceId, visitDate: t.visitDate })) {
        found.set(t.userId, "same-day");
      }
    }
    if (!found.size) continue;
    out.push({
      clientKey: v.clientKey!, place: v.customName ?? "", visitDate: v.visitDate,
      friends: [...found].map(([id, why]) => ({ ...person(byId.get(id)!), why })),
    });
    if (out.length >= 40) break;
  }
  res.json({ suggestions: out });
});

/** Waiting for you (tagged, not rated yet), and the shared visits you're in. */
outingsRouter.get("/outings", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Friends already, and a visit from before that still has them as a name: it's here the next time they look.
  await offerShared(userId, { since: true }).catch((e) => console.warn("Names waiting on a visit failed:", e));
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
    who: await asked(userId),
  });
});

/** "Is Meera the Aunty at your dinner?", for the app from 1.3.7 on. */
const asked = async (userId: string) => (await whoQuestions(userId).catch((e) => { console.warn("Asking who a name is failed:", e); return []; }))
  .map((q) => ({ clientKey: q.clientKey, place: q.place, visitDate: q.visitDate, name: q.name, person: person(q.person) }));

// Yes: they take the name's place on your visit and are asked if they were there. No: not asked about them again.
// 409 when it isn't a question any more (answered on another phone).
outingsRouter.post("/outings/who", requireAuth, async (req, res) => {
  const body = z.object({ clientKey: z.string().min(1).max(80), name: z.string().trim().min(1).max(60), personId: z.string().min(1).max(64), yes: z.boolean() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That didn't work. Try again." });
  const userId = me(req).userId;
  const done = await answerWho(userId, body.data.clientKey, body.data.name, body.data.personId, body.data.yes);
  if (!done) return res.status(409).json({ error: "That one's settled already.", who: await asked(userId) });
  res.json({ outing: done.outingId ? await outingView(done.outingId, userId) : null, who: await asked(userId) });
});

outingsRouter.get("/outings/:id", requireAuth, async (req, res) => {
  const view = await outingView(String(req.params.id), me(req).userId);
  if (!view) return res.status(404).json({ error: "That shared visit isn't there any more." });
  res.json({ outing: view });
});

// ---------- Guests who aren't on Chili yet ----------

// New guest links per person per day.
const guestTries = slidingWindow(60, 24 * 3_600_000, "outings.guestTries");
export const guestUrl = (token: string) => `${env.publicWebBase}/o/${token}`;

/**
 * Links sent for a visit while it was still being logged, for the names that are on it now it's saved. One sent from
 * a form that was then added to an earlier visit there ("Add to that visit?") has that form's key, which was never
 * saved: the same name at the same place that day is the same person.
 */
async function draftLinks(userId: string, clientKey: string, names: string[]) {
  const want = new Set(names.map(lower));
  const rows = (await prisma.outingGuest.findMany({ where: { invitedById: userId, clientKey: { not: null }, outingId: null }, orderBy: { createdAt: "desc" }, take: 200 }))
    .filter((r) => want.has(lower(r.name)));
  const strays = rows.filter((r) => r.clientKey !== clientKey && Date.now() - r.createdAt.getTime() < 86_400_000);
  if (!strays.length) return rows.filter((r) => r.clientKey === clientKey);
  const [visit, saved] = await Promise.all([
    prisma.visitEntry.findFirst({ where: { userId, clientKey }, select: { customName: true } }),
    prisma.visitEntry.findMany({ where: { userId, clientKey: { in: strays.map((r) => r.clientKey!) } }, select: { clientKey: true } }),
  ]);
  const has = new Set(saved.map((v) => v.clientKey));
  return rows.filter((r) => r.clientKey === clientKey
    || (strays.includes(r) && !has.has(r.clientKey) && lower(String((r.place as { name?: string } | null)?.name ?? "")) === lower(visit?.customName ?? "-")));
}

/**
 * The visit is saved: its links lead to it from now on. Whoever opened theirs first was already made a friend, so
 * they're tagged now, and told, like anyone else.
 */
export async function attachDrafts(userId: string, clientKey: string, outingId: string, names: string[]) {
  for (const d of await draftLinks(userId, clientKey, names)) {
    // The name as it's written on the visit, so the link and the guest list stay one person.
    const name = names.find((n) => lower(n) === lower(d.name)) ?? d.name;
    try {
      const took = await prisma.outingGuest.updateMany({ where: { token: d.token, outingId: null }, data: { outingId, name } });
      if (!took.count) continue;
    } catch (e) {
      // There's a link for that name on it already. Both were sent to the same person: this one stays a friend invite.
      if (e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002") continue;
      throw e;
    }
    // Read again: it may have been opened since.
    const claimedById = (await prisma.outingGuest.findUnique({ where: { token: d.token }, select: { claimedById: true } }))?.claimedById;
    if (claimedById) await seatGuest(outingId, name, claimedById, userId);
    if (d.claimedById) {
      const [from, visit] = await Promise.all([
        prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } }),
        prisma.outing.findUnique({ where: { id: outingId }, select: { place: true } }),
      ]);
      const place = visit ? placeOf(visit).name ?? "" : "";
      pushToUser(d.claimedById, (l: Lang) => pushText.outing(firstOf(from?.displayName, l), place, l),
        { thread: "outings", kind: "outing", collapseId: `outing-${outingId}`, data: { outingId }, from: userId }).catch(() => undefined);
    }
  }
}

/** The names on somebody's visit, with whoever came in through a guest link by their own name in place of the typed one. */
export async function claimedNames(outingId: string, names: string[]): Promise<string[]> {
  if (!names.length) return names;
  const links = (await prisma.outingGuest.findMany({ where: { outingId, claimedById: { not: null } }, select: { name: true, claimedById: true } }))
    .filter((l) => names.some((n) => lower(n) === lower(l.name)));
  if (!links.length) return names;
  const people = await prisma.outingMember.findMany({
    where: { outingId, userId: { in: links.map((l) => l.claimedById!) }, status: { in: ["invited", "joined"] } },
    select: { userId: true, user: { select: { displayName: true } } },
  });
  const out: string[] = [];
  for (const n of names) {
    const by = links.find((l) => lower(l.name) === lower(n))?.claimedById;
    const called = (by && people.find((p) => p.userId === by)?.user.displayName?.trim()) || n;
    if (!out.some((o) => lower(o) === lower(called))) out.push(called);
  }
  return out;
}

/**
 * A link for someone who was there but isn't one of your friends yet, on Chili or not: sent by WhatsApp or text from
 * the app. The page names who logged it and where; opened in Chili it makes them friends with whoever sent it and tags
 * them (POST /outings/claim). Makes the shared visit if there isn't one yet, and adds the name to who was there. Same
 * name, same link. With a `place`, it can be made before the visit is saved: it waits, and joins it then.
 */
outingsRouter.post("/outings/by-visit/:clientKey/guest-link", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const clientKey = z.string().min(6).max(80).safeParse(req.params.clientKey);
  const body = z.object({
    name: z.string().trim().min(1).max(60),
    place: z.object({ name: z.string().trim().min(1).max(200) }).optional(),
  }).safeParse(req.body);
  if (!clientKey.success || !body.success) return res.status(400).json({ error: "Who's the link for?" });
  const visit = await prisma.visitEntry.findFirst({ where: { userId, clientKey: clientKey.data, verdict: { not: null } } });
  const answer = (name: string, token: string, place: string | undefined, outing: Awaited<ReturnType<typeof outingView>>) => {
    const url = guestUrl(token);
    return { name, url, text: `I logged ${place?.trim() || "dinner"} with you on Chili. It's waiting for you here: ${url}`, outing };
  };
  if (!visit) {
    const { name, place } = body.data;
    if (!place) return res.status(404).json({ error: "Save the visit first." });
    const mine = { invitedById: userId, clientKey: clientKey.data };
    let draft = (await prisma.outingGuest.findMany({ where: mine })).find((d) => lower(d.name) === lower(name));
    if (draft?.claimedById) return res.status(409).json({ error: `${name} is already in.` });
    if (!draft) {
      if (!guestTries.take(userId)) return res.status(429).json({ error: "That's a lot of invites for one day. Try again tomorrow." });
      try {
        draft = await prisma.outingGuest.create({ data: { ...mine, token: crypto.randomBytes(12).toString("base64url"), name, place } });
      } catch (e) {
        if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
        draft = await prisma.outingGuest.findFirstOrThrow({ where: { ...mine, name } });
      }
    }
    return res.json(answer(name, draft.token, place.name, null));
  }

  let outingId = visit.outingId;
  if (outingId) {
    const member = await prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } } });
    if (member?.status !== "joined") outingId = null;
  }
  if (!outingId) outingId = await createOuting(userId, visit, [body.data.name], null);
  const outing = await prisma.outing.findUnique({ where: { id: outingId }, select: { guests: true, place: true } });
  if (!outing) return res.status(404).json({ error: "That shared visit isn't there any more." });
  const name = outing.guests.find((g) => lower(g) === lower(body.data.name)) ?? body.data.name;
  if (!outing.guests.includes(name)) {
    if (outing.guests.length >= MAX_GUESTS) return res.status(400).json({ error: "This visit already has the most people it can have." });
    await prisma.outing.update({
      where: { id: outingId },
      data: { guests: [...outing.guests, name], editedById: userId, editedAt: new Date(), editedWhat: "who" },
    });
  }

  await attachDrafts(userId, clientKey.data, outingId, [name]);
  let link = await prisma.outingGuest.findUnique({ where: { outingId_name: { outingId, name } } });
  if (link?.claimedById) return res.status(409).json({ error: `${name} is already in.` });
  if (link && guestLinkExpired(link)) {
    await prisma.outingGuest.deleteMany({ where: { token: link.token, claimedById: null } });
    link = null;
  }
  if (!link) {
    if (!guestTries.take(userId)) return res.status(429).json({ error: "That's a lot of invites for one day. Try again tomorrow." });
    try {
      link = await prisma.outingGuest.create({ data: { token: crypto.randomBytes(12).toString("base64url"), outingId, name, invitedById: userId } });
    } catch (e) {
      // Two taps at once: the other one made it.
      if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
      link = await prisma.outingGuest.findUniqueOrThrow({ where: { outingId_name: { outingId, name } } });
    }
  }
  res.json(answer(name, link.token, placeOf(outing).name, await outingView(outingId, userId)));
});

/**
 * Opening a guest link in the app, signed in: you're friends with whoever sent it (they sent it to you, you opened
 * it, like an invite link), and tagged on the visit, so you can add your own rating. Your name comes off the guest
 * list and your share of the bill becomes yours. One person per link; the same person again is fine.
 */
outingsRouter.post("/outings/claim/:token", requireAuth, async (req, res) => {
  const got = await claimLink(me(req).userId, String(req.params.token));
  res.status(got.status).json(got.body);
});

export async function claimLink(userId: string, raw: string): Promise<{ status: number; body: object }> {
  const answer = (status: number, body: object) => ({ status, body });
  const gone = () => answer(404, { error: "This invite has run out. Ask whoever sent it for a new link." });
  const token = z.string().regex(/^[A-Za-z0-9_-]{16}$/).safeParse(raw);
  if (!token.success) return gone();
  const link = await prisma.outingGuest.findUnique({ where: { token: token.data } });
  if (!link) return gone();
  if (link.invitedById === userId) return answer(400, { error: `That's your own link. Send it to ${link.name}.` });
  if (link.claimedById && link.claimedById !== userId) return answer(410, { error: "Someone's already used this invite. Ask for a new link." });
  if (!link.claimedById && guestLinkExpired(link)) return gone();
  const [blocked, inviter] = await Promise.all([
    blockedIds(userId),
    prisma.user.findUnique({ where: { id: link.invitedById }, select: personSelect }),
  ]);
  if (!inviter || blocked.has(inviter.id)) return gone();
  if (!link.claimedById) {
    const took = await prisma.outingGuest.updateMany({ where: { token: link.token, claimedById: null }, data: { claimedById: userId, claimedAt: new Date() } });
    if (took.count === 0) {
      const now = await prisma.outingGuest.findUnique({ where: { token: link.token }, select: { claimedById: true } });
      if (now?.claimedById !== userId) return answer(410, { error: "Someone's already used this invite. Ask for a new link." });
    } else {
      const added = await befriend(inviter.id, userId);
      const isNew = await creditInvite(userId, inviter.id);
      if (added) void pushFriendEvent(inviter.id, userId, "added", isNew ? await invitedCountOf(inviter.id).catch(() => 0) : 0);
    }
  }
  // Read after claiming: the visit may have been saved in between, and then one of the two seats them.
  const outingId = (await prisma.outingGuest.findUnique({ where: { token: link.token }, select: { outingId: true } }))?.outingId;
  if (!outingId) {
    // They're friends already; the visit turns up on its own once it's saved. An app that doesn't know `pending` shows the words.
    const first = inviter.displayName?.trim().split(/\s+/)[0] || "Your friend";
    return answer(409, { error: `You and ${first} are friends now. Their visit shows up here once they've saved it.`, pending: true, friend: person(inviter), ...(link.verdict ? { yourVerdict: link.verdict } : {}) });
  }
  if (!link.claimedById) await seatGuest(outingId, link.name, userId, inviter.id);
  // Offered the visit by name already, and now they've opened the link they were sent: that's a yes.
  else await prisma.outingMember.updateMany({ where: { outingId, userId, status: "invited", acceptedAt: null }, data: { acceptedAt: new Date() } });
  const view = await outingView(outingId, userId);
  if (!view) return gone();
  return answer(200, { outing: view, friend: person(inviter), ...(link.verdict ? { yourVerdict: link.verdict } : {}) });
}

/** "Yes, I was there": answered, with your rating still to come if you want to add one. Safe to send twice. */
outingsRouter.post("/outings/:id/accept", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const outingId = String(req.params.id);
  await prisma.outingMember.updateMany({ where: { outingId, userId, status: "invited", acceptedAt: null }, data: { acceptedAt: new Date() } });
  const outing = await outingView(outingId, userId);
  if (!outing) return res.status(404).json({ error: "That shared visit isn't there any more." });
  res.json({ outing });
});

/** "Wasn't me" or "not now": the tag goes, and nobody tags them on this one again. */
outingsRouter.post("/outings/:id/decline", requireAuth, async (req, res) => {
  const outingId = String(req.params.id), userId = me(req).userId;
  const asked = await prisma.outingMember.updateMany({ where: { outingId, userId, status: "invited", acceptedAt: null }, data: { status: "declined" } });
  await prisma.outingMember.updateMany({ where: { outingId, userId, status: "invited" }, data: { status: "declined" } });
  if (asked.count) await giveNameBack(outingId, userId);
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
  await prisma.$transaction([
    prisma.outingMember.update({ where: { outingId_userId: { outingId, userId } }, data: { status: "joined", visitClientKey: visit.clientKey } }),
    prisma.visitEntry.update({
      where: { id: visit.id },
      data: {
        outingId,
        visitDate: outing.visitDate,
        moment: outing.moment,
        ...(str("name") ? { customName: str("name") } : {}),
        // The kind and the cuisine stay as they sent them: they're about how this person files and ranks it.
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

/**
 * You deleted your visit: the others still went with you. Someone who only joined yours, or linked one of their own, may not
 * have your name on their visit, and then it said they went alone.
 */
export async function keepName(userId: string, outingId: string) {
  const [member, person, visits] = await Promise.all([
    prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } }, select: { status: true } }),
    prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } }),
    prisma.visitEntry.findMany({ where: { outingId, userId: { not: userId } }, select: { id: true, withNames: true } }),
  ]);
  const called = person?.displayName?.trim();
  if (member?.status !== "joined" || !called) return;
  const first = lower(called.split(/\s+/)[0]);
  for (const v of visits) {
    if (v.withNames.some((n) => lower(n) === lower(called) || lower(n) === first)) continue;
    await prisma.visitEntry.update({ where: { id: v.id }, data: { withNames: { push: called } } });
  }
}

/** Your visit leaves a shared visit (you deleted it, or unlinked it). The others keep theirs; an empty one goes. */
export async function leaveOuting(userId: string, outingId: string) {
  await prisma.outingMember.updateMany({ where: { outingId, userId }, data: { status: "left", visitClientKey: null } });
  await dropIfEmpty([outingId]);
}

/** Outings nobody's in any more, unless somebody who was there still owes somebody else who was. */
export async function dropIfEmpty(outingIds: string[]) {
  if (outingIds.length === 0) return;
  const owed = await stillOwed(outingIds);
  await prisma.outing.deleteMany({ where: { id: { in: outingIds.filter((id) => !owed.has(id)) }, members: { none: { status: "joined" } } } });
}

/**
 * Whoever logged it first corrected what kind of place it is (Apple files plenty of cafés as restaurants): friends who
 * haven't answered yet get the corrected one. Nobody's saved visit changes, and it isn't announced as an edit.
 */
export async function correctKind(visit: Prisma.VisitEntryGetPayload<object>, outing: { creatorId: string | null; place: Prisma.JsonValue }) {
  const now = (outing.place ?? {}) as Record<string, unknown>;
  const mine = visitPlace(visit);
  if (!visit.outingId || outing.creatorId !== visit.userId || now.key !== mine.key) return;
  if (now.experience === mine.experience && (now.cuisine ?? null) === (mine.cuisine ?? null)) return;
  await prisma.outing.update({
    where: { id: visit.outingId },
    data: { place: { ...now, experience: mine.experience, cuisine: mine.cuisine } as Prisma.InputJsonValue },
  });
}

/**
 * Someone in it changed a shared part on their own visit (the place, the day, the time of day): everyone's record
 * follows, last edit wins, and the app says who changed it. No push.
 */
export async function spreadShared(userId: string, visit: Prisma.VisitEntryGetPayload<object>, what: SharedPart[] = []) {
  if (!visit.outingId) return;
  const place = visitPlace(visit);
  const before = await prisma.outing.findUnique({ where: { id: visit.outingId }, select: { place: true } });
  const patch = spreadPatch(what, before ? placeOf(before).key : undefined, visit);
  await prisma.$transaction([
    prisma.outing.update({
      where: { id: visit.outingId },
      data: {
        ...(what.includes("place") ? { place: place as Prisma.InputJsonValue } : {}), visitDate: visit.visitDate, moment: visit.moment,
        editedById: userId, editedAt: new Date(), editedWhat: what.join(",") || null,
      },
    }),
    prisma.visitEntry.updateMany({
      where: { outingId: visit.outingId, id: { not: visit.id } },
      data: patch,
    }),
  ]);
}

export { MAX_TAGGED, sharedChanges };
