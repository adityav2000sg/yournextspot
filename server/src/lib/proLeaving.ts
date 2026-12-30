import { prisma } from "../prisma.js";
import { type ProTransaction } from "./appStore.js";

/**
 * Who leaves Chili Pro, how soon, and who comes back. Apple tells the server (App Store Server Notifications, version 2);
 * the phone never has to. Cancelling with Apple only turns renewing off: Pro stays until the time already given or paid
 * for is up, so "cancelled" and "ended" are two different days.
 */
export const LEAVING = ["cancelled", "kept", "ended", "failed", "refunded", "returned"] as const;
export type Leaving = (typeof LEAVING)[number];

/** What a notification means here, or null when it's about something else (a renewal, a price change, a test). */
export function leavingKind(type: unknown, subtype: unknown): Leaving | null {
  switch (type) {
    case "DID_CHANGE_RENEWAL_STATUS": return subtype === "AUTO_RENEW_DISABLED" ? "cancelled" : subtype === "AUTO_RENEW_ENABLED" ? "kept" : null;
    case "EXPIRED": return "ended";
    case "DID_FAIL_TO_RENEW": return "failed";
    case "REFUND": return "refunded";
    case "SUBSCRIBED": return subtype === "RESUBSCRIBE" ? "returned" : null;
    default: return null;
  }
}

/** Keeps it once, however often Apple sends it, and only for a subscription we know. */
export async function countLeaving(note: Record<string, unknown>, t: ProTransaction): Promise<void> {
  const kind = leavingKind(note.notificationType, note.subtype);
  if (!kind || typeof note.notificationUUID !== "string") return;
  if (!(await prisma.proSubscription.count({ where: { originalId: t.originalId } }))) return;
  const at = typeof note.signedDate === "number" ? new Date(note.signedDate) : t.signedAt;
  await prisma.proEvent.createMany({
    data: [{ id: note.notificationUUID, originalId: t.originalId, kind, productId: t.productId, trial: t.trial, at }], skipDuplicates: true,
  });
}

const DAY = 86_400_000;
const percent = (part: number, whole: number) => (whole ? Math.round((part / whole) * 1000) / 10 : null);
const plan = (id: string) => (id.endsWith(".yearly") ? "yearly" : id.endsWith(".monthly") ? "monthly" : "lifetime");

/** The last `days` days, counted in people's subscriptions, never TestFlight's. */
export async function proLeaving(days = 30, now = new Date()) {
  const since = new Date(now.getTime() - days * DAY);
  const [events, over] = await Promise.all([
    prisma.proEvent.findMany({
      where: { at: { gt: since, lte: now }, sub: { sandbox: false } }, orderBy: { at: "asc" },
      select: { originalId: true, kind: true, productId: true, trial: true, at: true, sub: { select: { startedAt: true } } },
    }),
    // Trials that ran out in this time: how many of them went on to pay.
    prisma.proSubscription.findMany({ where: { sandbox: false, trialEndsAt: { gt: since, lte: now } }, select: { productId: true, paidAt: true } }),
  ]);
  const count = (kind: Leaving, trial?: boolean) => new Set(events.filter((e) => e.kind === kind && (trial === undefined || e.trial === trial)).map((e) => e.originalId)).size;
  // Turned off and on again is a change of mind, so each person's last word is what counts as leaving.
  const last = new Map<string, (typeof events)[number]>();
  for (const e of events) if (e.kind === "cancelled" || e.kind === "kept") last.set(e.originalId, e);
  const gone = [...last.values()].filter((e) => e.kind === "cancelled"), inTrial = gone.filter((e) => e.trial);
  const day = (e: (typeof events)[number]) => (e.sub.startedAt ? (e.at.getTime() - e.sub.startedAt.getTime()) / DAY : null);
  const between = (from: number, to: number) => inTrial.filter((e) => { const d = day(e); return d !== null && d >= from && d < to; }).length;
  const paid = over.filter((s) => s.paidAt).length;
  return {
    cancelledInTrial: inTrial.length,
    // How far into the trial they left.
    trialDay: { first: between(-1, 1), firstWeek: between(1, 7), later: between(7, Infinity) },
    cancelledPaying: gone.length - inTrial.length,
    changedTheirMind: [...last.values()].filter((e) => e.kind === "kept").length,
    ended: count("ended"), failedToCharge: count("failed"), refunded: count("refunded"), returned: count("returned"),
    trialsOver: over.length, trialsPaid: paid, trialPaidPercent: percent(paid, over.length),
    byPlan: ["yearly", "monthly"].map((p) => {
      const o = over.filter((s) => plan(s.productId) === p), n = o.filter((s) => s.paidAt).length;
      return { plan: p, cancelled: gone.filter((e) => plan(e.productId) === p).length, trialsOver: o.length, trialsPaid: n, trialPaidPercent: percent(n, o.length) };
    }),
  };
}
