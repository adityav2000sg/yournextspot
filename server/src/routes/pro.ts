import { Router, type Request } from "express";
import { z } from "zod";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { isPro, proTransaction, readAppleJws } from "../lib/appStore.js";
import { saveProTransaction } from "../lib/pro.js";
import { countLeaving } from "../lib/proLeaving.js";
import { inviteOfferOf } from "../lib/inviteOffer.js";

/**
 * Chili Pro, mounted under /native. The phone decides what's unlocked (StoreKit); the server keeps a copy for what
 * lives here: the finish on the Wallet card, and the numbers.
 * - POST /me/pro: the app sends each verified transaction.
 * - GET /me/invite-offer: how close they are to 25% off for bringing friends, and their code once it's earned.
 * - POST /app-store/notifications: Apple says a subscription renewed, was cancelled, ended or was refunded.
 */
export const proRouter = Router();

const BUNDLE = "com.adityavaidya.chili";
const proTries = slidingWindow(60, 24 * 3_600_000, "pro.tries");
const Jws = z.string().min(100).max(20_000);

proRouter.post("/me/pro", requireAuth, async (req, res) => {
  const userId = (req as Request & { auth: AuthPayload }).auth.userId;
  if (!proTries.take(userId)) return res.status(429).json(TOO_MANY);
  const jws = Jws.safeParse(req.body?.transaction);
  if (!jws.success) return res.status(400).json({ error: "Couldn't read that purchase." });
  const payload = await readAppleJws(jws.data).catch(() => null);
  const t = payload && proTransaction(payload, BUNDLE);
  if (!t) return res.status(400).json({ error: "Couldn't read that purchase." });
  await saveProTransaction(t, userId);
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { proUntil: true } });
  res.json({ pro: isPro(user), expiresAt: user.proUntil });
});

proRouter.get("/me/invite-offer", requireAuth, async (req, res) => {
  const userId = (req as Request & { auth: AuthPayload }).auth.userId;
  res.set("Cache-Control", "private, no-store").json(await inviteOfferOf(userId));
});

/** Apple retries anything but a 200, so a notification that isn't ours is accepted and dropped. */
proRouter.post("/app-store/notifications", async (req, res) => {
  const jws = z.string().min(100).max(60_000).safeParse(req.body?.signedPayload);
  const note = jws.success ? await readAppleJws(jws.data).catch(() => null) : null;
  if (!note) return res.status(400).end();
  const inner = Jws.safeParse((note.data as { signedTransactionInfo?: unknown } | undefined)?.signedTransactionInfo);
  const payload = inner.success ? await readAppleJws(inner.data).catch(() => null) : null;
  const t = payload && proTransaction(payload, BUNDLE);
  if (t) {
    await saveProTransaction(t, null);
    await countLeaving(note, t);
  }
  res.status(200).end();
});
