import { prisma } from "../prisma.js";
import { pruneRevokedTokens } from "./auth.js";
import { pruneKept } from "./kept.js";
import { pruneReports } from "./moderation.js";
import { attachHitStore, namedLimiters, replayHit } from "./rateLimit.js";

/**
 * Keeps named rate-limit hits in the database (RateHit) so a deploy or restart doesn't hand everyone a fresh day of
 * friend requests, reports or photo reservations. Hits are buffered and written every few seconds; at startup the
 * last day of hits is read back into the limiters. Keys can be an account id or an IP address; rows are deleted
 * once they're older than the longest window (a day), so nothing is kept longer than the cap needs.
 */
const FLUSH_MS = 5_000;
const KEEP_MS = 25 * 3_600_000;
let buffer: { name: string; key: string; at: Date }[] = [];

async function flush() {
  if (buffer.length === 0) return;
  const rows = buffer.slice(0, 5_000);
  buffer = buffer.slice(rows.length);
  try {
    await prisma.rateHit.createMany({ data: rows });
  } catch (e) {
    console.warn("Couldn't save rate-limit hits (they still count until the next restart):", (e as Error).message);
  }
}

export async function startRateStore(): Promise<void> {
  // Read back first, then start recording, so replayed hits aren't written twice.
  try {
    const longest = Math.max(0, ...namedLimiters().map((l) => l.windowMs));
    if (longest > 0) {
      const rows = await prisma.rateHit.findMany({
        where: { at: { gte: new Date(Date.now() - longest) } },
        orderBy: { at: "asc" },
        take: 200_000,
      });
      for (const r of rows) replayHit(r.name, r.key, r.at.getTime());
      if (rows.length) console.log(`Rate limits: restored ${rows.length} recent hits.`);
    }
  } catch (e) {
    console.warn("Couldn't restore rate-limit hits:", (e as Error).message);
  }
  attachHitStore({ record: (name, key, at) => { buffer.push({ name, key: key.slice(0, 200), at: new Date(at) }); } });
  setInterval(() => { void flush(); }, FLUSH_MS).unref();
  const sweep = () => prisma.rateHit.deleteMany({ where: { at: { lt: new Date(Date.now() - KEEP_MS) } } }).catch(() => {});
  setInterval(sweep, 3_600_000).unref();
  void sweep();
  // Cancelled sign-ins past their expiry: nothing left to refuse.
  setInterval(() => { void pruneRevokedTokens().catch(() => {}); }, 3_600_000).unref();
  // Reports dealt with a year ago.
  setInterval(() => { void pruneKept().catch((e) => console.warn("Kept things not cleared:", (e as Error).message)); }, 3_600_000).unref();
  setInterval(() => { void pruneReports().catch((e) => console.warn("Old reports not cleared:", (e as Error).message)); }, 3_600_000).unref();
}
