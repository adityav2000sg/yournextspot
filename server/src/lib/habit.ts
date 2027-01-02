import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { notOurs } from "./growth.js";
import { nudgeNumbers, type NudgeRow } from "./nudges.js";

/**
 * Whether the habit is forming, for the daily email: what friends did for each other in the last week, and what came of
 * the "How was it?" alert. Totals only, never who or where.
 */
export type HabitWeek = { likes: number; comments: number; tagged: number; rated: number; asked?: NudgeRow };

export async function habitWeek(days = 7, now = new Date()): Promise<HabitWeek> {
  const since = new Date(now.getTime() - days * 86_400_000);
  const [[row], nudges] = await Promise.all([
    prisma.$queryRaw<Omit<HabitWeek, "asked">[]>(Prisma.sql`
      SELECT
        (SELECT COUNT(*) FROM "VisitChili" c JOIN "User" u ON u.id = c."userId" WHERE c."createdAt" >= ${since} AND c."createdAt" <= ${now} AND ${notOurs()})::int AS likes,
        (SELECT COUNT(*) FROM "VisitComment" c JOIN "User" u ON u.id = c."userId" WHERE c."createdAt" >= ${since} AND c."createdAt" <= ${now} AND ${notOurs()})::int AS comments,
        -- Tagged by somebody else: whoever logged it is a member of it too.
        (SELECT COUNT(*) FROM "OutingMember" m JOIN "User" u ON u.id = m."userId"
          WHERE m."createdAt" >= ${since} AND m."createdAt" <= ${now} AND m."invitedById" IS NOT NULL AND m."invitedById" <> m."userId" AND ${notOurs()})::int AS tagged,
        (SELECT COUNT(*) FROM "OutingMember" m JOIN "User" u ON u.id = m."userId"
          WHERE m."createdAt" >= ${since} AND m."createdAt" <= ${now} AND m."invitedById" IS NOT NULL AND m."invitedById" <> m."userId" AND m."visitClientKey" IS NOT NULL AND ${notOurs()})::int AS rated`),
    // The phones count these without saying whose they are, so ours are in them.
    nudgeNumbers(days).catch(() => [] as NudgeRow[]),
  ]);
  return { ...row, asked: nudges.find((n) => n.kind === "howWasIt") };
}

/** Two plain lines. Nothing at all when nothing happened, so a quiet week doesn't fill the email with zeros. */
export function habitLines(h: HabitWeek | undefined, days = 7): string {
  if (!h) return "";
  const out: string[] = [];
  if (h.likes + h.comments + h.tagged > 0) {
    out.push(`Between friends, last ${days} days (without us): ${h.likes} likes, ${h.comments} comments. Tagged on a friend's visit: ${h.tagged}, of whom ${h.rated} added their own rating.`);
  }
  const a = h.asked;
  if (a && a.sent + a.opened + a.logged + a.off > 0) {
    out.push(`"How was it?" alerts, last ${days} days (everyone, us included): ${a.sent} sent, ${a.opened} opened, ${a.logged} logged, ${a.off} switched off.`);
  }
  return out.join("\n");
}
