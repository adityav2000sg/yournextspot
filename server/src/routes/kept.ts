import { Router, type Request } from "express";
import { z } from "zod";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { TOO_MANY, slidingWindow } from "../lib/rateLimit.js";
import { prisma } from "../prisma.js";

/**
 * Small things someone sets in the app that a new phone should have too: the year goal, taste, "Not for me" and what
 * they chose for a guide. Only their owner ever reads them, and nothing here looks inside: each is text under a name.
 */
export const keptRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;

const MOST = 400;
// "goal.2027", "taste.budget", "guide.São Paulo": a kind, a dot, and a name without line breaks.
const key = z.string().max(160).regex(/^[a-z]{2,20}\.[^\p{Cc}]{1,120}$/u);
// Postgres can't hold a NUL in text.
const value = z.string().max(60_000).refine((v) => !v.includes("\0"));
const body = z.object({ values: z.record(key, value).refine((v) => Object.keys(v).length <= 100) });
const writes = slidingWindow(600, 3_600_000, "kept.write");

const all = async (userId: string) =>
  Object.fromEntries((await prisma.keptValue.findMany({ where: { userId }, take: MOST })).map((r) => [r.key, r.value]));

keptRouter.get("/kept", requireAuth, async (req, res) => {
  res.set("Cache-Control", "private, no-store").json({ values: await all(me(req).userId) });
});

/** Saves the ones named; the others stay as they are. */
keptRouter.put("/kept", requireAuth, async (req, res) => {
  const { userId } = me(req), parsed = body.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "That didn't look right." });
  if (!writes.take(userId)) return res.status(429).json(TOO_MANY);
  const entries = Object.entries(parsed.data.values), keys = entries.map(([k]) => k);
  const others = await prisma.keptValue.count({ where: { userId, key: { notIn: keys } } });
  if (others + keys.length > MOST) return res.status(409).json({ error: "That's as much as we can keep." });
  const now = new Date();
  for (const [k, v] of entries) {
    // Safe to repeat, and two phones at once don't trip over each other.
    await prisma.keptValue.createMany({ data: [{ userId, key: k, value: v, changedAt: now }], skipDuplicates: true });
    await prisma.keptValue.updateMany({ where: { userId, key: k, NOT: { value: v } }, data: { value: v, changedAt: now } });
  }
  res.json({ ok: true });
});
