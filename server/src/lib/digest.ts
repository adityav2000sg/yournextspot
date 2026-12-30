import { NOT_REPORTED } from "./moderation.js";
import { prisma } from "../prisma.js";
import { pushToUser, hasPush } from "./push.js";
import { blockedIds } from "./social.js";
import { sealedFor } from "./sealed.js";

/**
 * G9 Sunday digest: "3 friends tried new spots this week", once a week, Sunday around 6pm where each person is.
 * Only when at least two friends who share their visits logged something new that week; never for an empty week.
 * Runs hourly and sends to the people whose local time is Sunday 18:00-18:59; a sent-marker (AiUsage row) stops repeats.
 */
export function digestLine(friends: string[], spots: number): { title: string; body: string } | null {
  if (friends.length < 2 || spots < 2) return null;
  const first = friends[0].split(/\s+/)[0];
  const others = friends.length - 1;
  return {
    title: `${friends.length} friends tried new spots this week`,
    body: `${first} and ${others} other${others === 1 ? "" : "s"} found ${spots} new places. Have a look before you plan next week.`,
  };
}

/** True when it's Sunday, 18:00 to 18:59, in that zone. */
export function isDigestHour(timeZone: string | null | undefined, at = new Date()): boolean {
  try {
    const parts = new Intl.DateTimeFormat("en-GB", { timeZone: timeZone || "Asia/Singapore", weekday: "short", hour: "numeric", hourCycle: "h23" }).formatToParts(at);
    const wd = parts.find((p) => p.type === "weekday")?.value;
    const h = Number(parts.find((p) => p.type === "hour")?.value);
    return wd === "Sun" && h === 18;
  } catch {
    return false;
  }
}

export async function runDigest(now = new Date()): Promise<number> {
  if (!hasPush) return 0;
  const week = now.toISOString().slice(0, 10);
  const people = await prisma.user.findMany({
    where: { pushTokens: { some: { friends: true } } },
    select: { id: true, timeZone: true },
  });
  let sent = 0;
  for (const p of people) {
    if (!isDigestHour(p.timeZone, now)) continue;
    const marker = `digest:${p.id}`;
    const done = await prisma.aiUsage.findFirst({ where: { kind: marker, day: { gte: new Date(now.getTime() - 6 * 86_400_000).toISOString().slice(0, 10) } } });
    if (done) continue;
    const blocked = await blockedIds(p.id);
    const links = await prisma.friendship.findMany({ where: { status: "accepted", OR: [{ requesterId: p.id }, { addresseeId: p.id }] }, select: { requesterId: true, addresseeId: true } });
    const friendIds = links.map((l) => (l.requesterId === p.id ? l.addresseeId : l.requesterId)).filter((id) => !blocked.has(id));
    if (friendIds.length < 2) continue;
    const visits = await prisma.visitEntry.findMany({
      where: { userId: { in: friendIds }, user: { shareVisits: true }, verdict: { not: null }, justMe: false, ...NOT_REPORTED, NOT: sealedFor(p.id), createdAt: { gte: new Date(now.getTime() - 7 * 86_400_000) } },
      select: { userId: true, customName: true, user: { select: { displayName: true } } },
    });
    const by = new Map<string, string>();
    for (const v of visits) by.set(v.userId, v.user.displayName ?? "A friend");
    const spots = new Set(visits.map((v) => (v.customName ?? "").toLowerCase())).size;
    const line = digestLine([...by.values()], spots);
    if (!line) continue;
    await prisma.aiUsage.upsert({ where: { day_kind: { day: week, kind: marker } }, create: { day: week, kind: marker, count: 1 }, update: { count: { increment: 1 } } });
    if (await pushToUser(p.id, line, { thread: "digest", kind: "digest", collapseId: `digest-${week}` })) sent++;
  }
  return sent;
}

export function startDigest() {
  const run = () => runDigest().catch((e) => console.warn("Digest failed:", (e as Error).message));
  // Just after the top of each hour.
  const first = 3_600_000 - (Date.now() % 3_600_000) + 120_000;
  setTimeout(() => { void run(); setInterval(run, 3_600_000).unref(); }, first).unref();
}
