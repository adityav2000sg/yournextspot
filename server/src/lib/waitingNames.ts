import crypto from "node:crypto";
import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { blockedIds } from "./social.js";
import { visitPlace } from "./friendStats.js";
import { slidingWindow } from "./rateLimit.js";
import { pushToUser } from "./push.js";
import { firstOf, pushText, type Lang } from "./pushText.js";
import { GUEST_LINK_MS, MAX_TAGGED, claimShares, friendForName, isPastVisit, type Bill } from "./outings.js";

/**
 * People typed onto a visit by name before they were on Chili ("Meera"), and what happens when they join.
 *
 * The visit's own link (/o/...) says exactly who it's for. But the app also offers a plain "Invite Meera to Chili", and
 * a friend at the same table may add them first: then they're friends, and the visit stayed a name nobody looked up.
 * So whenever two people become friends, the names waiting on each other's visits are checked. Only a name that can mean
 * nobody else is taken, and they're asked ("Were you there?") like anyone tagged: the bill and photos wait for their yes.
 * A nickname, or a name two people have, is never guessed: whoever made the visit is asked (`unsurePlace`).
 */

const lower = (s: string) => s.trim().toLowerCase();

// Offers per person per day, whoever they come from: someone who types a hundred names doesn't fill a stranger's list.
const offers = slidingWindow(40, 24 * 3_600_000, "waitingNames.offers");

/** A shared visit made from one of your own visits, with you in it. */
export async function createOuting(userId: string, visit: Prisma.VisitEntryGetPayload<object>, guests: string[], bill: Bill | null): Promise<string> {
  const created = await prisma.outing.create({
    data: {
      creatorId: userId,
      place: visitPlace(visit) as Prisma.InputJsonValue,
      visitDate: visit.visitDate,
      moment: visit.moment,
      guests,
      ...(bill ? { bill: bill as unknown as Prisma.InputJsonValue } : {}),
      members: { create: { userId, status: "joined", visitClientKey: visit.clientKey } },
    },
  });
  // Sent twice at once (a slow line, tried again): the first one is the shared visit, or a friend was asked twice.
  const first = await prisma.visitEntry.updateMany({ where: { id: visit.id, outingId: visit.outingId }, data: { outingId: created.id } });
  if (first.count) return created.id;
  const now = (await prisma.visitEntry.findUnique({ where: { id: visit.id }, select: { outingId: true } }))?.outingId;
  if (!now) return created.id;
  await prisma.outing.delete({ where: { id: created.id } });
  return now;
}

/**
 * Somebody takes a typed name's place: on the visit, off the guest list, and their share is theirs. `yes` when they
 * opened the link they were sent, which answers "were you there?"; otherwise they're still asked.
 */
export async function seatGuest(outingId: string, name: string, userId: string, inviterId: string, yes = true) {
  const acceptedAt = yes ? new Date() : null;
  const key = { outingId_userId: { outingId, userId } };
  const member = await prisma.outingMember.findUnique({ where: key });
  if (!member) {
    await prisma.outingMember.create({ data: { outingId, userId, invitedById: inviterId, acceptedAt } }).catch((e) => {
      if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
    });
  } else if (yes && (member.status === "declined" || member.status === "left")) {
    await prisma.outingMember.update({ where: key, data: { status: "invited", invitedById: inviterId, acceptedAt } });
  }
  const outing = await prisma.outing.findUnique({ where: { id: outingId }, select: { guests: true, bill: true } });
  if (!outing) return;
  // The name at the table is them now.
  const bill = outing.bill as unknown as Bill | null;
  const theirs = bill ? claimShares(bill, [{ name, claimedById: userId }]) : null;
  await prisma.outing.update({
    where: { id: outingId },
    data: {
      guests: outing.guests.filter((g) => lower(g) !== lower(name)),
      ...(theirs ? { bill: theirs as unknown as Prisma.InputJsonValue } : {}),
    },
  });
  // And on everyone's own visit: their friends see who came by name, and the app no longer sends a visit just for this.
  const [person, visits] = await Promise.all([
    prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } }),
    prisma.visitEntry.findMany({ where: { outingId, userId: { not: userId } }, select: { id: true, withNames: true } }),
  ]);
  const called = person?.displayName?.trim();
  if (!called) return;
  for (const v of visits) {
    if (!v.withNames.some((n) => lower(n) === lower(name))) continue;
    const withNames = [...v.withNames.filter((n) => lower(n) !== lower(name) && lower(n) !== lower(called)), called];
    await prisma.visitEntry.update({ where: { id: v.id }, data: { withNames } });
  }
}

type Someone = { id: string; displayName: string | null };

/** The accepted friends of each of these people, by name, with when they became friends. */
async function friendsOf(ids: string[]): Promise<Map<string, (Someone & { since: Date })[]>> {
  const pick = { select: { id: true, displayName: true } } as const;
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: { in: ids } }, { addresseeId: { in: ids } }] },
    select: { requesterId: true, addresseeId: true, createdAt: true, requester: pick, addressee: pick },
  });
  const out = new Map<string, (Someone & { since: Date })[]>(ids.map((id) => [id, []]));
  for (const r of rows) {
    out.get(r.requesterId)?.push({ ...r.addressee, since: r.createdAt });
    out.get(r.addresseeId)?.push({ ...r.requester, since: r.createdAt });
  }
  return out;
}

/** The one typed name that can only mean `who`, among everyone it could mean. Null when two names do, or none. */
export function nameFor(who: string, names: string[], people: Someone[]): string | null {
  const everyone = [...new Map(people.map((p) => [p.id, p])).values()];
  const hits = names.filter((n) => friendForName(n, everyone) === who);
  return hits.length === 1 ? hits[0] : null;
}

/**
 * Offers `who` the shared visits their name is waiting on, where a friend of theirs was at the table. `since`: only
 * visits from before they were friends, for people who already are; a name typed afterwards, on an app that offers
 * friends as you type, meant somebody else. Returns what was offered, newest visit first.
 */
export async function offerShared(who: string, opts: { from?: string; since: boolean }): Promise<{ outingId: string; by: string }[]> {
  const me = await prisma.user.findUnique({ where: { id: who }, select: { displayName: true, bannedAt: true } });
  if (!me?.displayName?.trim() || me.bannedAt) return [];
  const mine = (await friendsOf([who])).get(who)!;
  const near = new Map(mine.filter((f) => !opts.from || f.id === opts.from).map((f) => [f.id, f.since]));
  if (!near.size) return [];
  const rows = await prisma.outing.findMany({
    where: {
      guests: { isEmpty: false },
      AND: [{ members: { some: { userId: { in: [...near.keys()] }, status: "joined" } } }, { members: { none: { userId: who } } }],
    },
    orderBy: { visitDate: "desc" },
    take: 200,
    select: { id: true, creatorId: true, guests: true, createdAt: true, members: { select: { userId: true, status: true, user: { select: { id: true, displayName: true } } } } },
  });
  if (!rows.length) return [];
  const blocked = await blockedIds(who);
  const known = await friendsOf([...new Set(rows.flatMap((o) => o.members.filter((m) => m.status === "joined").map((m) => m.userId)))]);
  const out: { outingId: string; by: string }[] = [];
  for (const o of rows) {
    const table = o.members.filter((m) => m.status === "joined").map((m) => m.userId);
    if (o.members.length > MAX_TAGGED || o.members.some((m) => blocked.has(m.userId))) continue;
    // Whoever made it is the likeliest to have typed the name; failing that, a friend who was there.
    const by = [o.creatorId, ...table].find((id): id is string => !!id && table.includes(id) && near.has(id) && (!opts.since || near.get(id)! >= o.createdAt));
    if (!by) continue;
    const name = nameFor(who, o.guests, [...table.flatMap((id) => known.get(id) ?? []), ...o.members.map((m) => m.user)]);
    if (!name || !offers.take(who)) continue;
    if (await takeName(o.id, name, who, by)) out.push({ outingId: o.id, by });
  }
  return out;
}

/** The name is theirs from here on, so an app sending its old guest list again doesn't bring it back or drop them. */
async function takeName(outingId: string, name: string, who: string, by: string): Promise<boolean> {
  const claim = { claimedById: who, claimedAt: new Date() };
  const link = (await prisma.outingGuest.findMany({ where: { outingId } })).find((l) => lower(l.name) === lower(name));
  if (link) {
    // A link was sent for that name. Somebody else opened it: then it's them.
    if (!(await prisma.outingGuest.updateMany({ where: { token: link.token, claimedById: null }, data: claim })).count) return false;
  } else {
    try {
      await prisma.outingGuest.create({ data: { token: crypto.randomBytes(12).toString("base64url"), outingId, name, invitedById: by, ...claim } });
    } catch (e) {
      if (e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002") return false;   // the same moment, from another friend
      throw e;
    }
  }
  await seatGuest(outingId, name, who, by, false);
  return true;
}

/** `by`'s own recent visits that name `who` and aren't shared yet: shared with them now, which is what typing the name was for. */
async function shareNamed(by: string, who: string): Promise<string[]> {
  const visits = await prisma.visitEntry.findMany({
    where: { userId: by, outingId: null, justMe: false, verdict: { not: null }, clientKey: { not: null }, withNames: { isEmpty: false }, createdAt: { gte: new Date(Date.now() - GUEST_LINK_MS) } },
    orderBy: { visitDate: "desc" },
    take: 40,
  });
  if (!visits.length) return [];
  const friends = (await friendsOf([by])).get(by)!;
  const out: string[] = [];
  for (const v of visits) {
    const name = nameFor(who, v.withNames, friends);
    if (!name || !offers.take(who)) continue;
    const outingId = await createOuting(by, v, v.withNames, null);
    if (await takeName(outingId, name, who, by)) out.push(outingId);
  }
  return out;
}

/** Two people just became friends, however it happened. Never throws: being friends doesn't depend on it. */
export async function nowFriends(a: string, b: string): Promise<void> {
  for (const [who, by] of [[a, b], [b, a]]) {
    try {
      if ((await blockedIds(who)).has(by)) continue;
      const offered = [...(await offerShared(who, { from: by, since: false })).map((o) => o.outingId), ...(await shareNamed(by, who))];
      if (!offered.length) continue;
      // One alert, for the latest; the rest wait quietly under Waiting on you.
      const [from, [last]] = await Promise.all([
        prisma.user.findUnique({ where: { id: by }, select: { displayName: true } }),
        prisma.outing.findMany({ where: { id: { in: offered } }, orderBy: { visitDate: "desc" }, take: 1 }),
      ]);
      if (!last) continue;
      const place = String((last.place as { name?: string } | null)?.name ?? "");
      void pushToUser(who, (l: Lang) => isPastVisit(last.visitDate) ? pushText.outingPast(firstOf(from?.displayName, l), l) : pushText.outing(firstOf(from?.displayName, l), place, l),
        { thread: "outings", kind: "outing", collapseId: `outing-${last.id}`, data: { outingId: last.id }, from: by }).catch(() => undefined);
    } catch (e) {
      console.warn("Names waiting on a visit failed:", e);
    }
  }
}

/** "Is Meera the Aunty at your dinner?": one name on one of your visits, and the friend it may be. */
type Unsure = { visitId: string; clientKey: string; place: string; visitDate: Date; name: string; person: { id: string; displayName: string | null; avatarAt: Date | null } };

const firstWord = (s: string) => lower(s).split(/\s+/)[0];
const words = (s: string) => new Set(lower(s).split(/\s+/));

/**
 * The names on `maker`'s recent visits that nobody answers to, each with a friend who joined Chili after that visit was
 * logged and could be them. Newest visit first, the newest friend first. A friend who had Chili already was offered as
 * they typed, so isn't asked about, nor is one whose answer is in: on the visit, or a no. "Tom Baker" is never asked
 * about somebody who shares neither name; a single word ("Aunty") can be anyone.
 */
async function unsure(maker: string): Promise<Unsure[]> {
  const visits = await prisma.visitEntry.findMany({
    where: { userId: maker, justMe: false, verdict: { not: null }, clientKey: { not: null }, withNames: { isEmpty: false }, createdAt: { gte: new Date(Date.now() - GUEST_LINK_MS) } },
    orderBy: [{ visitDate: "desc" }, { id: "asc" }],
    take: 40,
    select: {
      id: true, clientKey: true, customName: true, visitDate: true, createdAt: true, withNames: true, notThem: true,
      outing: { select: { members: { select: { userId: true, status: true, user: { select: { id: true, displayName: true } } } }, guestLinks: { select: { name: true, claimedById: true } } } },
    },
  });
  if (!visits.length) return [];
  const oldest = visits.reduce((a, v) => (v.createdAt < a ? v.createdAt : a), visits[0].createdAt);
  const friends = (await friendsOf([maker])).get(maker)!;
  const people = await prisma.user.findMany({
    where: { id: { in: friends.map((f) => f.id) }, createdAt: { gt: oldest }, bannedAt: null },
    orderBy: { createdAt: "desc" },
    take: 50,
    select: { id: true, displayName: true, avatarAt: true, createdAt: true },
  });
  if (!people.length) return [];
  const mine = await blockedIds(maker);
  const blocks = new Map<string, Set<string>>();
  // A no is for the name, not only for that visit; and after two, they aren't one of the names you use.
  const noes = visits.flatMap((v) => v.notThem);
  const out: Unsure[] = [];
  for (const v of visits) {
    const members = v.outing?.members ?? [];
    const table = members.filter((m) => m.status === "invited" || m.status === "joined").map((m) => m.user);
    if (members.length > MAX_TAGGED || (members.length && !members.some((m) => m.userId === maker && m.status === "joined"))) continue;
    const taken = new Set((v.outing?.guestLinks ?? []).filter((l) => l.claimedById).map((l) => lower(l.name)));
    for (const name of v.withNames) {
      if (taken.has(lower(name)) || friendForName(name, table)) continue;
      const known = friendForName(name, friends);
      // One friend from before has exactly this name: it's them, and the app offers to tag them.
      if (known && !people.some((p) => p.id === known && p.createdAt > v.createdAt)) continue;
      const typed = words(name);
      for (const p of people) {
        if (p.createdAt <= v.createdAt || !p.displayName?.trim() || mine.has(p.id) || members.some((m) => m.userId === p.id)) continue;
        const no = noes.filter((n) => n.personId === p.id);
        if (no.some((n) => lower(n.name) === lower(name))) continue;
        const theirs = words(p.displayName);
        const shares = [...typed].some((w) => theirs.has(w));
        if (!shares && no.length >= 2) continue;
        if (typed.size > 1 && !shares) continue;
        // Friends share the typed name ("Meera", with two Meeras): then it's one of them, and nobody else.
        if (!shares && friends.some((f) => f.displayName && firstWord(f.displayName) === firstWord(name))) continue;
        if (members.length) {
          if (!blocks.has(p.id)) blocks.set(p.id, await blockedIds(p.id));
          if (members.some((m) => blocks.get(p.id)!.has(m.userId))) continue;
        }
        out.push({ visitId: v.id, clientKey: v.clientKey!, place: v.customName?.trim() ?? "", visitDate: v.visitDate, name, person: { id: p.id, displayName: p.displayName, avatarAt: p.avatarAt } });
      }
    }
  }
  return out;
}

/**
 * What to ask `maker` in the app: one question per name, and one per person, so a new friend is asked about at most
 * once at a time. Three at most; the rest come once these are answered.
 */
export async function whoQuestions(maker: string): Promise<Omit<Unsure, "visitId">[]> {
  const names = new Set<string>(), people = new Set<string>();
  const out: Omit<Unsure, "visitId">[] = [];
  for (const { visitId, ...q } of await unsure(maker)) {
    const key = `${visitId}|${lower(q.name)}`;
    if (names.has(key) || people.has(q.person.id)) continue;
    names.add(key); people.add(q.person.id);
    out.push(q);
    if (out.length === 3) break;
  }
  return out;
}

/**
 * `maker` answered. Yes: the person takes the name's place and is asked "Were you there?" like anyone tagged; the visit
 * becomes a shared one if it wasn't. No: never asked about them for that name again. Null: it isn't an open question
 * (answered on another phone, or never was one), so nothing changes.
 */
export async function answerWho(maker: string, clientKey: string, name: string, personId: string, yes: boolean): Promise<{ outingId: string | null } | null> {
  const q = (await unsure(maker)).find((u) => u.clientKey === clientKey && lower(u.name) === lower(name) && u.person.id === personId);
  if (!q) return null;
  if (!yes) {
    await prisma.notThem.createMany({ data: [{ visitId: q.visitId, personId, name: q.name }], skipDuplicates: true });
    return { outingId: null };
  }
  const visit = await prisma.visitEntry.findUniqueOrThrow({ where: { id: q.visitId } });
  const outingId = visit.outingId ?? await createOuting(maker, visit, visit.withNames, null);
  if (!(await takeName(outingId, q.name, personId, maker))) return { outingId };
  const from = await prisma.user.findUnique({ where: { id: maker }, select: { displayName: true } });
  void pushToUser(personId, (l: Lang) => isPastVisit(visit.visitDate) ? pushText.outingPast(firstOf(from?.displayName, l), l) : pushText.outing(firstOf(from?.displayName, l), q.place, l),
    { thread: "outings", kind: "outing", collapseId: `outing-${outingId}`, data: { outingId }, from: maker }).catch(() => undefined);
  return { outingId };
}

/** For the alert that `who` is a friend now: the latest visit whose typed name may be theirs. Never tags: only `maker` can say. */
export async function unsurePlace(maker: string, who: string): Promise<string | null> {
  return (await unsure(maker)).find((u) => u.person.id === who)?.place || null;
}

/** They said no to a visit they were offered by name: the name was somebody else's, so it goes back, with its share. */
export async function giveNameBack(outingId: string, userId: string): Promise<void> {
  const link = await prisma.outingGuest.findFirst({ where: { outingId, claimedById: userId } });
  const outing = link ? await prisma.outing.findUnique({ where: { id: outingId }, select: { guests: true, bill: true } }) : null;
  if (!link || !outing) return;
  const bill = outing.bill as unknown as Bill | null;
  await prisma.$transaction([
    prisma.outingGuest.delete({ where: { token: link.token } }),
    prisma.outing.update({
      where: { id: outingId },
      data: {
        guests: [...outing.guests.filter((g) => lower(g) !== lower(link.name)), link.name],
        ...(bill ? { bill: { ...bill, parts: bill.parts.map(({ userId: u, ...p }) => (u === userId ? { ...p, name: link.name } : { ...(u ? { userId: u } : {}), ...p })) } as unknown as Prisma.InputJsonValue } : {}),
      },
    }),
  ]);
  const called = (await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } }))?.displayName?.trim();
  if (!called) return;
  for (const v of await prisma.visitEntry.findMany({ where: { outingId, userId: { not: userId } }, select: { id: true, withNames: true } })) {
    if (v.withNames.includes(called)) await prisma.visitEntry.update({ where: { id: v.id }, data: { withNames: v.withNames.map((n) => (n === called ? link.name : n)) } });
  }
}
