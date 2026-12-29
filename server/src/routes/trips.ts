import { Prisma } from "@prisma/client";
import { Router, type Request } from "express";
import { z } from "zod";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { TOO_MANY, slidingWindow } from "../lib/rateLimit.js";
import { prisma } from "../prisma.js";

/**
 * Trips Chili planned, kept with the account so a new phone has them.
 * - Only their owner ever reads them. The app makes and changes them; here they're a copy, held as sent.
 * - The app leaves out anything that came from a calendar entry (a table already booked) before it sends one.
 * - The latest change wins, by the time the phone made it. A deleted trip leaves its id behind, so another phone drops it too.
 */
export const tripsRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

const MOST = 300;
const id = z.string().regex(/^[A-Za-z0-9-]{8,64}$/);
const changedAt = z.coerce.date().transform((d) => new Date(Math.min(d.getTime(), Date.now()))); // a phone set to next year doesn't win for a year
const body = z.object({ changedAt, trip: z.record(z.unknown()) });
/** A two-week trip is about 40 KB. */
const LARGEST = 200_000;
const writes = slidingWindow(600, 3_600_000, "trips.write");

tripsRouter.get("/trips", requireAuth, async (req, res) => {
  const rows = await prisma.tripPlan.findMany({ where: { userId: me(req).userId }, orderBy: { changedAt: "desc" }, take: MOST * 2 });
  res.set("Cache-Control", "private, no-store").json({ trips: rows.map((r) => ({ id: r.id, changedAt: r.changedAt, trip: r.trip })) });
});

/** Saves one, unless a later change is already here. Answers what is kept now. */
async function keep(userId: string, tripId: string, at: Date, trip: Prisma.InputJsonValue | null) {
  const data = { trip: trip ?? Prisma.DbNull, changedAt: at };
  // Both steps are safe to repeat, and two phones at once end up with the later of the two.
  await prisma.tripPlan.createMany({ data: [{ userId, id: tripId, ...data }], skipDuplicates: true });
  await prisma.tripPlan.updateMany({ where: { userId, id: tripId, changedAt: { lt: at } }, data });
}

tripsRouter.put("/trips/:id", requireAuth, async (req, res) => {
  const { userId } = me(req), key = id.safeParse(req.params.id), parsed = body.safeParse(req.body);
  if (!key.success || !parsed.success) return res.status(400).json({ error: "That trip didn't look right." });
  if (JSON.stringify(parsed.data.trip).length > LARGEST) return res.status(413).json({ error: "That trip is too big to save." });
  if (!writes.take(userId)) return res.status(429).json(TOO_MANY);
  const there = await prisma.tripPlan.findUnique({ where: { userId_id: { userId, id: key.data } }, select: { id: true } });
  if (!there && (await prisma.tripPlan.count({ where: { userId, NOT: { trip: { equals: Prisma.DbNull } } } })) >= MOST) return res.status(409).json({ error: "That's as many trips as we can keep." });
  await keep(userId, key.data, parsed.data.changedAt, parsed.data.trip as Prisma.InputJsonValue);
  res.json({ ok: true });
});

tripsRouter.delete("/trips/:id", requireAuth, async (req, res) => {
  const { userId } = me(req), key = id.safeParse(req.params.id);
  const at = changedAt.safeParse(req.query.changedAt ?? new Date());
  if (!key.success || !at.success) return res.status(400).json({ error: "That trip didn't look right." });
  if (!writes.take(userId)) return res.status(429).json(TOO_MANY);
  await keep(userId, key.data, at.data, null);
  res.json({ ok: true });
});
