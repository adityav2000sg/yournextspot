import { Router } from "express";
import { z } from "zod";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { filtersSchema, understand } from "../lib/askChili.js";

export const askRouter = Router();
const asks = slidingWindow(60, 24 * 3_600_000, "ask.understand");

const body = z.object({
  question: z.string().trim().min(1).max(300),
  today: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  previous: filtersSchema.nullish(),
});

/** What a question means, as filters the phone can search with. `filters: null` means: match the words on the phone. */
askRouter.post("/ask/understand", requireAuth, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const parsed = body.safeParse(req.body);
  // The phone's own date, within a day of ours, so "yesterday" is right in every time zone.
  if (!parsed.success || !(Math.abs(Date.parse(`${parsed.data.today}T12:00:00Z`) - Date.now()) < 48 * 3_600_000)) {
    return res.status(400).json({ error: "Ask in a few words." });
  }
  const { question, today, previous } = parsed.data;
  const { userId } = (req as typeof req & { auth: AuthPayload }).auth;
  if (!asks.take(userId)) return res.json({ filters: null });
  res.json({ filters: await understand(question, today, previous) });
});
