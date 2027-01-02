import type { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { claimShares, friendForName, nameShares, type Bill } from "./outings.js";
import { debtsOf, nameKey, pot, shareKey, userKey, type Debt, type Key, type Mark } from "./tab.js";

/** The tab's rows out of the database: the same reading of a bill wherever it's shown. */

type Seat = { userId: string; status: string; user: { id: string; displayName: string | null } };
type OutingRow = { id: string; bill: Prisma.JsonValue; place: Prisma.JsonValue; paidBy: string | null; members: Seat[] };
const countryOf = (o: { place: Prisma.JsonValue }) => (o.place as { country?: string | null } | null)?.country ?? null;

/** What a bill's view says about who paid and who's paid them back. */
export async function billTab(o: OutingRow, bill: Bill) {
  if (!o.paidBy) return {};
  const [marks, links] = await Promise.all([
    prisma.tabMark.findMany({ where: { outingId: o.id } }),
    prisma.outingGuest.findMany({ where: { outingId: o.id, claimedById: { not: null } }, select: { name: true, claimedById: true } }),
  ]);
  const { now, debts } = read({ ...o, bill: bill as unknown as Prisma.JsonValue, paidBy: o.paidBy, guestLinks: links, tabMarks: marks });
  return { paidBy: now(o.paidBy), paid: debts.filter((d) => !d.back && d.cents === 0).map((d) => d.debtor), claimed: debts.filter((d) => !d.back && d.claimed && d.cents > 0).map((d) => d.debtor) };
}

/**
 * One bill with its ticks, and who each key on it means now. A typed name that has since joined through its link is that
 * person, on old bills and old ticks too. So is a name that isn't on the bill any more and is somebody at the table: "Ana"
 * typed in, then Ana tagged in its place. Otherwise she'd owe her share again and be owed what "Ana" paid.
 */
function read(o: Omit<OutingRow, "id" | "paidBy"> & { paidBy: string; guestLinks: { name: string; claimedById: string | null }[]; tabMarks: Mark[] }) {
  // Whoever said no gave their name back. Whoever deleted their visit still has their share.
  const people = o.members.filter((m) => m.status !== "declined").map((m) => m.user);
  const bill = nameShares(claimShares(o.bill as unknown as Bill, o.guestLinks), people);
  const onBill = new Set(bill.parts.map(shareKey));
  const typed = bill.parts.filter((p) => !p.userId && p.name).map((p) => ({ id: nameKey(p.name!), displayName: p.name! }));
  const now = (k: Key): Key => {
    if (k.startsWith("u:")) return k;
    const by = o.guestLinks.find((l) => l.claimedById && nameKey(l.name) === k)?.claimedById ?? (onBill.has(k) ? null : friendForName(k.slice(2), people));
    // Or the same name written out: "Sam", then "Sam Lee".
    return by ? userKey(by) : onBill.has(k) ? k : friendForName(k.slice(2), typed) ?? k;
  };
  // Someone who said they weren't there has nothing to get back from it.
  const no = new Set(o.members.filter((m) => m.status === "declined").map((m) => userKey(m.userId)));
  const marks = o.tabMarks.map((m) => ({ ...m, debtor: now(m.debtor), payer: now(m.payer) })).filter((m) => onBill.has(m.debtor) || !no.has(m.debtor));
  return { bill, now, debts: debtsOf(bill, countryOf(o), now(o.paidBy), marks) };
}

/** People with a tick on a bill who aren't on the visit any more, by id. An account that's been deleted isn't in it. */
async function takenOff(rows: { members: { userId: string }[]; tabMarks: Mark[] }[]) {
  const ids = new Set(rows.flatMap((o) => o.tabMarks.flatMap((m) => [m.debtor, m.payer]).filter((k) => k.startsWith("u:")).map((k) => k.slice(2)).filter((id) => !o.members.some((m) => m.userId === id))));
  const found = ids.size ? await prisma.user.findMany({ where: { id: { in: [...ids] } }, select: { id: true, displayName: true, avatarAt: true } }) : [];
  return new Map(found.map((u) => [userKey(u.id), u]));
}

export type TabBill = {
  outingId: string; clientKey: string | null; place: string; country: string | null; visitDate: Date; currency: string; pot: string;
  people: { id: string; displayName: string | null; avatarAt: Date | null }[]; names: string[];
  debts: Debt[];
  /** Still on the visit, by account or by name; and those who can open its bill in the app, so they can say money came. */
  here: Set<Key>; sees: Set<Key>;
  /** Every key that means this person in the ticks as they're saved. */
  aliases: (k: Key) => Key[];
};

/**
 * Every bill they're in on that says who paid: said they were there, or logged it. Newest first. Someone who deleted their
 * visit keeps a bill until their part of it is settled: whoever paid was the only one who could say the money came, and
 * their friends owed them for good.
 */
export async function billsOf(userId: string, only?: string[]): Promise<TabBill[]> {
  const rows = await prisma.outing.findMany({
    where: {
      paidBy: { not: null }, ...(only ? { id: { in: only } } : {}),
      members: { some: { userId, OR: [{ status: "joined" }, { status: "left" }, { status: "invited", acceptedAt: { not: null } }] } },
    },
    orderBy: { visitDate: "desc" }, take: 500,
    include: {
      members: { select: { userId: true, status: true, acceptedAt: true, visitClientKey: true, user: { select: { id: true, displayName: true, avatarAt: true } } } },
      guestLinks: { where: { claimedById: { not: null } }, select: { name: true, claimedById: true } }, tabMarks: true,
    },
  });
  const off = await takenOff(rows);
  return rows.flatMap((o) => {
    if (!o.bill) return [];
    const { bill, now, debts: all } = read({ ...o, paidBy: o.paidBy! });
    const country = countryOf(o), place = o.place as { name?: string } | null;
    const debts = all.filter((d) => !d.back || !d.payer.startsWith("u:") || off.has(d.payer) || o.members.some((m) => userKey(m.userId) === d.payer));
    const gone = debts.flatMap((d) => (d.back && !o.members.some((m) => userKey(m.userId) === d.payer) ? off.get(d.payer) ?? [] : []));
    const typed = [...o.guests, ...o.guestLinks.map((l) => l.name), ...o.tabMarks.flatMap((m) => [m.debtor, m.payer]).filter((k) => k.startsWith("n:")).map((k) => k.slice(2))];
    const mine = userKey(userId), you = o.members.find((m) => m.userId === userId);
    // Gone from the visit: only what they owe or are owed themselves, and off the list once that's settled.
    if (you?.status === "left" && !debts.some((d) => (only || d.cents > 0) && (d.payer === mine || d.debtor === mine))) return [];
    return [{
      outingId: o.id, clientKey: you?.visitClientKey ?? null, place: place?.name ?? "", country, visitDate: o.visitDate,
      // Someone who took the visit off their own phone is still who owes it: "Someone" owed AED 408 before.
      currency: bill.currency, pot: pot(bill.currency, country), people: [...o.members.map((m) => m.user), ...gone], names: [...bill.parts.map((p) => p.name).filter((n): n is string => Boolean(n)), ...o.guests], debts,
      here: new Set([...o.members.filter((m) => m.status !== "declined").map((m) => userKey(m.userId)), ...bill.parts.map(shareKey), ...o.guests.map(nameKey)]),
      sees: new Set(o.members.filter((m) => m.status === "joined" || m.status === "left" || (m.status === "invited" && m.acceptedAt)).map((m) => userKey(m.userId))),
      aliases: (k) => [...new Set([k, ...typed.map(nameKey).filter((n) => now(n) === k)])],
    }];
  });
}

/**
 * Which of these shared visits still carry money between two people who were there, now that everyone may have deleted
 * theirs. Without this, whoever owed could make it vanish by being the last to delete. Settled within a day counts too,
 * so Undo has something to go back to.
 */
export async function stillOwed(outingIds: string[]): Promise<Set<string>> {
  const rows = await prisma.outing.findMany({
    where: { id: { in: outingIds }, paidBy: { not: null } },
    include: {
      members: { select: { userId: true, status: true, acceptedAt: true, user: { select: { id: true, displayName: true, avatarAt: true } } } },
      guestLinks: { where: { claimedById: { not: null } }, select: { name: true, claimedById: true } }, tabMarks: true,
    },
  });
  const yesterday = Date.now() - 86_400_000, off = await takenOff(rows);
  return new Set(rows.filter((o) => {
    if (!o.bill) return false;
    const there = new Set(o.members.filter((m) => m.status === "joined" || m.status === "left" || (m.status === "invited" && m.acceptedAt)).map((m) => userKey(m.userId)));
    return read({ ...o, paidBy: o.paidBy! }).debts
      .some((d) => there.has(d.debtor) && (there.has(d.payer) || (d.back && off.has(d.payer))) && (d.cents > 0 || (d.settledAt && d.settledAt.getTime() > yesterday)));
  }).map((o) => o.id));
}

/** The debts on a bill that are between two people, with the money's direction: + is owed to `me`. */
export const between = (b: TabBill, me: Key, them: Key) => b.debts.filter((d) => (d.payer === me && d.debtor === them) || (d.payer === them && d.debtor === me))
  .map((d) => ({ ...d, signed: d.payer === me ? d.cents : -d.cents }));
