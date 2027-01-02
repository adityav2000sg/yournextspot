import { prisma } from "../prisma.js";
import { addDays, sgDay } from "./growthDays.js";

/**
 * How many people the Pro screen wins over, and from where: a daily count, never who. It shares the first open's
 * table, under flows named "pro-...". `first` is the phone saying this is the first time ever for this person, so
 * the share of people (not of openings) who start a trial can be worked out.
 */
export const PRO_FROM = ["trip", "picks", "guide", "ask", "hottakes", "setup", "settings", "open", "answer", "home", "friends", "receipt", "list", "filter", "past", "tab", "calendar", "other"] as const;
export const PRO_DID = ["seen", "trial", "bought"] as const;
export type ProFrom = (typeof PRO_FROM)[number];
export type ProDid = (typeof PRO_DID)[number];

export async function countPro(from: ProFrom, did: ProDid, first: boolean, day = sgDay()) {
  const flow = `pro-${from}`, steps = first ? [did, `${did}-first`] : [did];
  // The row is made first and then added to, so two phones at once on a new day can't trip over each other.
  await prisma.setupStepDay.createMany({ data: steps.map((step) => ({ day, flow, step })), skipDuplicates: true });
  await prisma.setupStepDay.updateMany({ where: { day, flow, step: { in: steps } }, data: { count: { increment: 1 } } });
}

const share = (part: number, whole: number) => (whole ? Math.round((part / whole) * 1000) / 10 : null);

/** The last `days` days. The share is of people seeing Pro for the first time who started a trial or bought for the first time. */
export async function proFunnel(days = 30, today = sgDay()) {
  const rows = await prisma.setupStepDay.groupBy({
    by: ["flow", "step"],
    where: { flow: { startsWith: "pro-" }, day: { gt: addDays(today, -days), lte: today } },
    _sum: { count: true },
  });
  const sum = (step: string, from?: ProFrom) =>
    rows.filter((r) => r.step === step && (!from || r.flow === `pro-${from}`)).reduce((n, r) => n + (r._sum.count ?? 0), 0);
  const line = (from?: ProFrom) => ({
    opened: sum("seen", from), people: sum("seen-first", from), trials: sum("trial", from), bought: sum("bought", from),
  });
  const all = line();
  return {
    ...all,
    trialPercent: share(sum("trial-first"), all.people),
    boughtPercent: share(sum("bought-first"), all.people),
    from: PRO_FROM.map((from) => ({ from, ...line(from) })).filter((l) => l.opened || l.trials || l.bought),
  };
}
