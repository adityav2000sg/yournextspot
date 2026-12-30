import { Router, type Request } from "express";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { blockedIds } from "../lib/social.js";
import { safeTimeZone } from "../lib/friendStats.js";
import { DEMO_FRIEND_CODE } from "../lib/demoFriend.js";
import { critics } from "../lib/critics.js";
import { guideBook, guideBooks } from "../lib/guideProgress.js";
import { METRICS, boardRow, inPeriod, ranks, type Period } from "../lib/leaderboard.js";

/**
 * Guide progress ("6 of Asia's 50 Best Bars") and friends' leaderboards. Mounted under /native.
 */
export const boardsRouter = Router();

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}

const tickSelect = { customName: true, customCategory: true, city: true, visitDate: true } as const;

/** Every guide list with how many of its places you've been to. */
boardsRouter.get("/guides/progress", requireAuth, async (req, res) => {
  const visits = await prisma.visitEntry.findMany({ where: { userId: me(req).userId, verdict: { not: null } }, select: tickSelect, take: 20_000 });
  res.json({ guides: guideBooks(visits) });
});

/** One list in full, in its own order, with the places you've been to marked. */
boardsRouter.get("/guides/progress/:id", requireAuth, async (req, res) => {
  const visits = await prisma.visitEntry.findMany({ where: { userId: me(req).userId, verdict: { not: null } }, select: tickSelect, take: 20_000 });
  const out = guideBook(String(req.params.id), visits);
  if (!out) return res.status(404).json({ error: "That guide isn't here any more." });
  res.json(out);
});

const criticsBody = z.object({
  places: z.array(z.object({ name: z.string().trim().min(1).max(160), kind: z.enum(["restaurant", "coffee", "bar"]), city: z.string().trim().max(100) })).max(500),
});
const criticAsks = slidingWindow(300, 24 * 3_600_000, "critics");

/** Which best lists name each of these places, in the order sent. The verdicts stay on the phone, and nothing is kept. */
boardsRouter.post("/critics", requireAuth, (req, res) => {
  const parsed = criticsBody.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Which places?" });
  if (!criticAsks.take(me(req).userId)) return res.status(429).json({ error: "That's a lot for one day. Try again tomorrow." });
  res.set("Cache-Control", "private, no-store").json({ places: parsed.data.places.map(critics) });
});

const MAX_BOARD_FRIENDS = 300;

/**
 * You and your friends this month (or this year, or all time): new spots, cities, guide places and visits. Counts
 * only. Friends are in it while they share their visits with friends and haven't sat out (User.leaderboards), and
 * never anyone blocked either way. You're always on your own board.
 */
boardsRouter.get("/leaderboard", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const period = z.enum(["month", "year", "all"]).catch("month").parse(req.query.period) as Period;
  const tz = safeTimeZone(req.query.tz);
  const [blocked, rows, self] = await Promise.all([
    blockedIds(userId),
    prisma.friendship.findMany({
      where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
      select: { requesterId: true, addresseeId: true },
    }),
    prisma.user.findUnique({ where: { id: userId }, select: { id: true, displayName: true, avatarAt: true, leaderboards: true } }),
  ]);
  if (!self) return res.status(404).json({ error: "Account not found." });
  const friendIds = rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)).filter((id) => !blocked.has(id));
  const friends = await prisma.user.findMany({
    where: { id: { in: friendIds }, shareVisits: true, leaderboards: true, NOT: { friendCode: DEMO_FRIEND_CODE } },
    select: { id: true, displayName: true, avatarAt: true },
    take: MAX_BOARD_FRIENDS,
  });
  const people = [self, ...friends];
  const visits = await prisma.visitEntry.findMany({
    // Friends see these numbers, so "just me" visits never count, yours included.
    where: { userId: { in: people.map((p) => p.id) }, verdict: { not: null }, justMe: false },
    select: { userId: true, applePlaceId: true, customName: true, customCategory: true, customArea: true, city: true, visitDate: true },
    take: 150_000,
  });
  const byUser = new Map<string, typeof visits>();
  for (const v of visits) {
    const list = byUser.get(v.userId);
    if (list) list.push(v);
    else byUser.set(v.userId, [v]);
  }
  const within = inPeriod(period, new Date(), tz);
  const board = people.map((p) => boardRow(p.id, byUser.get(p.id) ?? [], within));
  const ranked = Object.fromEntries(METRICS.map((m) => [m, ranks(board, m)]));
  res.set("Cache-Control", "no-store").json({
    period,
    // Whether you show on your friends' boards (Settings > Sharing).
    youShow: self.leaderboards,
    people: board.map((r) => {
      const p = people.find((x) => x.id === r.userId)!;
      return {
        friend: { id: p.id, name: p.displayName ?? "Friend", avatarVersion: p.avatarAt ? p.avatarAt.getTime() : null },
        me: p.id === userId,
        newSpots: r.newSpots,
        cities: r.cities,
        guidePlaces: r.guidePlaces,
        visits: r.visits,
        rank: Object.fromEntries(METRICS.map((m) => [m, ranked[m].get(r.userId) ?? null])),
      };
    }),
  });
});
