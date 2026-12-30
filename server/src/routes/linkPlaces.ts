import { Router, type Request } from "express";
import { z } from "zod";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { placeOf, rememberPlace } from "../lib/linkPlaces.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";

/**
 * Which place a shared post is about (lib/linkPlaces.ts). Mounted under /native.
 * POST /links/place/find {url} gives {place}, null when nobody has said.
 * POST /links/place {url, place} is your answer. A place sent to a friend with its link counts as one too (routes/chats.ts).
 */
export const linkPlacesRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const findTries = slidingWindow(200, 24 * 3_600_000, "links.placeFinds");
const sayTries = slidingWindow(100, 24 * 3_600_000, "links.placeSays");
const url = z.string().trim().url().max(2000);

linkPlacesRouter.post("/links/place/find", requireAuth, async (req, res) => {
  const body = z.object({ url }).safeParse(req.body);
  if (!body.success) return res.json({ place: null });
  if (!findTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
  res.json({ place: await placeOf(me(req).userId, body.data.url) });
});

linkPlacesRouter.post("/links/place", requireAuth, async (req, res) => {
  const body = z.object({ url, place: z.object({ key: z.string().max(200), name: z.string().max(200), lat: z.number(), lng: z.number() }) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which place?" });
  if (!sayTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
  res.json({ kept: await rememberPlace(me(req).userId, body.data.url, body.data.place) });
});
