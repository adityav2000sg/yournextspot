import { shares, wholeMoney, type Bill } from "./outings.js";

/**
 * The tab: who owes whom, added up over shared bills. The rules that need no database, so tests can load them.
 *
 * A person is a key: "u:<user id>" for someone on Chili, "n:<name in small letters>" for a name typed in. Money is whole
 * cents (whole yen too: ¥1,200 is 120000), so nothing drifts. A bill counts once somebody has said who paid it.
 */
export type Key = string;
export const userKey = (id: string): Key => `u:${id}`;
export const nameKey = (name: string): Key => `n:${name.trim().toLowerCase().replace(/\s+/g, " ")}`;
export const isKey = (k: string) => /^u:[^\s]{1,40}$/.test(k) || /^n:.{1,60}$/.test(k);

export type Mark = { debtor: Key; payer: Key; cents: number; claimed: boolean; before?: number | null; createdAt: Date };
export type Debt = {
  debtor: Key; payer: Key;
  /** Their whole share, and what of it is still to pay. */
  share: number; cents: number;
  /** They say they've paid; whoever paid the bill hasn't agreed. Still counts as owed until they do. */
  claimed: boolean;
  /** When it was last settled, once nothing's left. */
  settledAt: Date | null;
  /** What had been agreed so far, and what a tick for all of it writes down. */
  had: number; full: number;
  /** Paid too much, because the bill went down afterwards or they came off the split: whoever paid the bill owes the difference back. */
  back?: true;
};

export const toCents = (n: number) => Math.round(n * 100);

/** "S$93.30", "¥6250", "40.00 AED": as the app writes it. */
export function showMoney(currency: string, cents: number, country?: string | null) {
  const whole = wholeMoney(currency, country) && cents % 100 === 0;
  const n = (Math.abs(cents) / 100).toFixed(whole ? 0 : 2);
  const s = /^[A-Z]{3}$/.test(currency) ? `${n} ${currency}` : `${currency}${n}`;
  return cents < 0 ? `−${s}` : s;
}

const CODES: Record<string, string> = {
  S$: "SGD", US$: "USD", "£": "GBP", "€": "EUR", "₹": "INR", HK$: "HKD", A$: "AUD", NZ$: "NZD", C$: "CAD", RM: "MYR", "₩": "KRW", "฿": "THB", "₱": "PHP",
  "₫": "VND", Rp: "IDR", NT$: "TWD", "₺": "TRY", "₪": "ILS", R$: "BRL", MX$: "MXN", R: "ZAR", "₽": "RUB", "₴": "UAH", "zł": "PLN", "₦": "NGN", "৳": "BDT",
};
/** Signs that mean another money from one country to the next, as the app reads them (Currency.code(forSymbol:) in CostField.swift). */
const SHARED: Record<string, { by: Record<string, string>; or: string }> = {
  $: { by: { SG: "SGD", HK: "HKD", AU: "AUD", NZ: "NZD", CA: "CAD", TW: "TWD", MX: "MXN" }, or: "USD" },
  "¥": { by: { CN: "CNY" }, or: "JPY" },
  Rs: { by: { LK: "LKR", NP: "NPR" }, or: "PKR" },
};
/** What a bill's sign stands for: "$" is the US's in New York and Canada's in Toronto. A sign nobody knows stays itself. */
export function currencyCode(sign: string, country?: string | null): string {
  if (/^[A-Za-z]{3}$/.test(sign)) return sign.toUpperCase();
  const s = SHARED[sign];
  return s ? s.by[country?.toUpperCase() ?? ""] ?? s.or : CODES[sign] ?? sign;
}

/** One sum for each kind of money: yen and yuan are both "¥" and stay apart, "$" in New York and "USD" in Singapore are one. */
export const pot = (currency: string, country?: string | null) => `${currencyCode(currency, country)}|${wholeMoney(currency, country) ? 0 : 2}`;

export const shareKey = (s: { userId?: string; name?: string }): Key => (s.userId ? userKey(s.userId) : nameKey(s.name ?? ""));

/** What everyone else on one bill owes whoever paid it. */
export function debtsOf(bill: Bill, country: string | null | undefined, paidBy: Key | null, marks: Mark[]): Debt[] {
  if (!paidBy) return [];
  const each = new Map<Key, number>();
  for (const s of shares(bill, country)) each.set(shareKey(s), (each.get(shareKey(s)) ?? 0) + toCents(s.amount));
  // Ticked under a typed name and again once they'd joined: the later one.
  const latest = (debtor: Key, payer: Key) => marks.filter((x) => x.debtor === debtor && x.payer === payer).sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime())[0];
  const agreed = (m?: Mark) => (!m ? 0 : m.claimed ? m.before ?? 0 : m.cents);
  // Taken off the split after paying: no share any more, and what they paid is theirs again.
  for (const m of marks) if (m.payer === paidBy && !each.has(m.debtor)) each.set(m.debtor, 0);
  return [...each].filter(([k]) => k !== paidBy).flatMap(([k, share]): Debt[] => {
    // Sent back only if it came after what it's sent back from. Without that, putting right who paid would turn an old tick
    // the other way into money owed twice. A new tick writes down what it all comes to, so older ones are in it already.
    const m = latest(k, paidBy), sent = latest(paidBy, k), b = m && sent && sent.createdAt > m.createdAt ? sent : undefined;
    const paid = agreed(m), returned = agreed(b), left = share - (paid - returned);
    const cents = Math.max(0, left);
    const debt: Debt = { debtor: k, payer: paidBy, share, cents, claimed: Boolean(m?.claimed), settledAt: cents === 0 && m ? m.createdAt : null, had: paid - returned, full: share };
    // A cent either way is an even split falling differently, not money to send back.
    const over = paid - share, still = over - returned > 1 ? over - returned : 0;
    const theirs = share > 0 ? [debt] : [];
    if (cents > 0 || over <= 1) return theirs;
    return [...theirs, { debtor: paidBy, payer: k, share: over, cents: still, claimed: Boolean(b?.claimed), settledAt: still === 0 && b ? b.createdAt : null, had: returned, full: over, back: true }];
  });
}

export type Payment = { from: Key; to: Key; cents: number };

/**
 * The fewest payments that leave everyone square. People split into groups that settle among themselves; a group of n
 * needs n - 1 payments, so the more groups the better. Up to twelve people that's worked out exactly; a bigger table
 * takes the largest debt to the largest credit each time, which is close.
 */
export function fewestPayments(debts: { debtor: Key; payer: Key; cents: number }[]): Payment[] {
  const net = new Map<Key, number>();
  for (const d of debts) {
    net.set(d.debtor, (net.get(d.debtor) ?? 0) - d.cents);
    net.set(d.payer, (net.get(d.payer) ?? 0) + d.cents);
  }
  const people = [...net].filter(([, c]) => c !== 0).sort((a, b) => a[0].localeCompare(b[0]));
  const settle = (group: [Key, number][]): Payment[] => {
    const owe = group.filter(([, c]) => c < 0).map(([k, c]) => ({ k, c: -c }));
    const due = group.filter(([, c]) => c > 0).map(([k, c]) => ({ k, c }));
    const out: Payment[] = [];
    while (owe.length && due.length) {
      owe.sort((a, b) => b.c - a.c); due.sort((a, b) => b.c - a.c);
      const cents = Math.min(owe[0].c, due[0].c);
      out.push({ from: owe[0].k, to: due[0].k, cents });
      owe[0].c -= cents; due[0].c -= cents;
      if (!owe[0].c) owe.shift();
      if (!due[0].c) due.shift();
    }
    return out;
  };
  const n = people.length;
  if (n === 0) return [];
  if (n > 12) return settle(people);
  const full = (1 << n) - 1;
  const sum = new Array<number>(full + 1).fill(0);
  for (let m = 1; m <= full; m++) { const low = 31 - Math.clz32(m & -m); sum[m] = sum[m & (m - 1)] + people[low][1]; }
  // best[m]: the most groups that settle on their own among the people in m, taken off one person at a time.
  const best = new Array<number>(full + 1).fill(0), from = new Array<number>(full + 1).fill(0);
  for (let m = 1; m <= full; m++) {
    let top = -1;
    for (let i = 0; i < n; i++) if (m & (1 << i) && best[m ^ (1 << i)] > top) { top = best[m ^ (1 << i)]; from[m] = m ^ (1 << i); }
    best[m] = top + (sum[m] === 0 ? 1 : 0);
  }
  const out: Payment[] = [];
  let group: [Key, number][] = [];
  for (let m = full; m; m = from[m]) {
    if (sum[m] === 0 && group.length) { out.push(...settle(group)); group = []; }
    group.push(people[31 - Math.clz32(m ^ from[m])]);
  }
  out.push(...settle(group));
  return out.sort((a, b) => b.cents - a.cents);
}
