import type { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { claimShares, nameShares, type Bill } from "./outings.js";
import { debtsOf, nameKey, pot, userKey, type Debt, type Key } from "./tab.js";

/** The tab's rows out of the database: the same reading of a bill wherever it's shown. */

type OutingRow = { id: string; bill: Prisma.JsonValue; place: Prisma.JsonValue; paidBy: string | null };
const countryOf = (o: { place: Prisma.JsonValue }) => (o.place as { country?: string | null } | null)?.country ?? null;

/** What a bill's view says about who paid and who's paid them back. */
export async function billTab(o: OutingRow, bill: Bill) {
  if (!o.paidBy) return {};
  const [marks, links] = await Promise.all([
    prisma.tabMark.findMany({ where: { outingId: o.id } }),
    prisma.outingGuest.findMany({ where: { outingId: o.id, claimedById: { not: null } }, select: { name: true, claimedById: true } }),
  ]);
  const now = joined(links);
  const debts = debtsOf(claimShares(bill, links), countryOf(o), now(o.paidBy), marks.map((m) => ({ ...m, debtor: now(m.debtor), payer: now(m.payer) })));
  return { paidBy: now(o.paidBy), paid: debts.filter((d) => !d.back && d.cents === 0).map((d) => d.debtor), claimed: debts.filter((d) => !d.back && d.claimed && d.cents > 0).map((d) => d.debtor) };
}

/** A typed name that has since joined through its link is that person, on old bills and old ticks too. */
const joined = (links: { name: string; claimedById: string | null }[]) => (k: Key): Key => {
  const by = links.find((l) => l.claimedById && nameKey(l.name) === k)?.claimedById;
  return by ? userKey(by) : k;
};

export type TabBill = {
  outingId: string; clientKey: string | null; place: string; country: string | null; visitDate: Date; currency: string; pot: string;
  people: { id: string; displayName: string | null; avatarAt: Date | null }[]; names: string[];
  debts: Debt[];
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
      members: { select: { userId: true, status: true, visitClientKey: true, user: { select: { id: true, displayName: true, avatarAt: true } } } },
      guestLinks: { where: { claimedById: { not: null } }, select: { name: true, claimedById: true } }, tabMarks: true,
    },
  });
  return rows.flatMap((o) => {
    if (!o.bill) return [];
    const now = joined(o.guestLinks);
    // Whoever said no gave their name back. Whoever deleted their visit still has their share.
    const people = o.members.filter((m) => m.status !== "declined").map((m) => m.user);
    const bill = nameShares(claimShares(o.bill as unknown as Bill, o.guestLinks), people);
    const country = countryOf(o), place = o.place as { name?: string } | null;
    const debts = debtsOf(bill, country, now(o.paidBy!), o.tabMarks.map((m) => ({ ...m, debtor: now(m.debtor), payer: now(m.payer) })));
    const mine = userKey(userId), you = o.members.find((m) => m.userId === userId);
    // Gone from the visit: only what they owe or are owed themselves, and off the list once that's settled.
    if (you?.status === "left" && !debts.some((d) => (only || d.cents > 0) && (d.payer === mine || d.debtor === mine))) return [];
    return [{
      outingId: o.id, clientKey: you?.visitClientKey ?? null, place: place?.name ?? "", country, visitDate: o.visitDate,
      // Someone who took the visit off their own phone is still who owes it: "Someone" owed AED 408 before.
      currency: bill.currency, pot: pot(bill.currency, country), people: o.members.map((m) => m.user), names: [...bill.parts.map((p) => p.name).filter((n): n is string => Boolean(n)), ...o.guests], debts,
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
      members: { where: { OR: [{ status: { in: ["joined", "left"] } }, { acceptedAt: { not: null } }], NOT: { status: "declined" } }, select: { userId: true, user: { select: { id: true, displayName: true, avatarAt: true } } } },
      guestLinks: { where: { claimedById: { not: null } }, select: { name: true, claimedById: true } }, tabMarks: true,
    },
  });
  const yesterday = Date.now() - 86_400_000;
  return new Set(rows.filter((o) => {
    if (!o.bill) return false;
    const now = joined(o.guestLinks), there = new Set(o.members.map((m) => userKey(m.userId)));
    const bill = nameShares(claimShares(o.bill as unknown as Bill, o.guestLinks), o.members.map((m) => m.user));
    return debtsOf(bill, countryOf(o), now(o.paidBy!), o.tabMarks.map((m) => ({ ...m, debtor: now(m.debtor), payer: now(m.payer) })))
      .some((d) => there.has(d.payer) && there.has(d.debtor) && (d.cents > 0 || (d.settledAt && d.settledAt.getTime() > yesterday)));
  }).map((o) => o.id));
}

/** The debts on a bill that are between two people, with the money's direction: + is owed to `me`. */
export const between = (b: TabBill, me: Key, them: Key) => b.debts.filter((d) => (d.payer === me && d.debtor === them) || (d.payer === them && d.debtor === me))
  .map((d) => ({ ...d, signed: d.payer === me ? d.cents : -d.cents }));
