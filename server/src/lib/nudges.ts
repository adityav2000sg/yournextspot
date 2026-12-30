import { prisma } from "../prisma.js";
import { sgDay } from "./growth.js";

/**
 * Whether the app's own notifications help: a daily count per kind, never who, which place or where. It shares the first
 * open's table, under flows named "nudge-...". `logged` is the place being logged within two days, `off` its switch.
 * Judged by `logged` against `off`; `opened` is only for context (docs/brand/VOICE.md).
 */
export const NUDGE_KINDS = ["arrival", "walkPast", "favourites", "table", "howWasIt", "friends", "recap", "share", "lastCall", "other"] as const;
export const NUDGE_DID = ["sent", "opened", "logged", "off"] as const;
export type NudgeKind = (typeof NUDGE_KINDS)[number];
export type NudgeDid = (typeof NUDGE_DID)[number];

export async function countNudge(kind: NudgeKind, step: NudgeDid, day = sgDay()) {
  const flow = `nudge-${kind}`;
  await prisma.setupStepDay.createMany({ data: [{ day, flow, step }], skipDuplicates: true });
  await prisma.setupStepDay.updateMany({ where: { day, flow, step }, data: { count: { increment: 1 } } });
}

export type NudgeRow = { kind: string } & Record<NudgeDid, number>;

/** The last `days` days, the kind sent most first. */
export async function nudgeNumbers(days = 28, today = sgDay()): Promise<NudgeRow[]> {
  const from = new Date(Date.parse(`${today}T00:00:00Z`) - (days - 1) * 86_400_000).toISOString().slice(0, 10);
  const rows = await prisma.setupStepDay.groupBy({
    by: ["flow", "step"], where: { flow: { startsWith: "nudge-" }, day: { gte: from, lte: today } }, _sum: { count: true },
  });
  const out = new Map<string, NudgeRow>();
  for (const r of rows) {
    const kind = r.flow.slice(6), row = out.get(kind) ?? { kind, sent: 0, opened: 0, logged: 0, off: 0 };
    if ((NUDGE_DID as readonly string[]).includes(r.step)) row[r.step as NudgeDid] = r._sum.count ?? 0;
    out.set(kind, row);
  }
  return [...out.values()].sort((a, b) => b.sent - a.sent || a.kind.localeCompare(b.kind));
}
