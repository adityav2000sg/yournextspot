import { Router, type Request } from "express";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { guideCities } from "../lib/guide.js";
import { canVerify, connectLink, inboxOn, readDelivery, rightVerifyToken, signedByMeta, takeIn } from "../lib/instagram.js";
import { slidingWindow } from "../lib/rateLimit.js";

/**
 * Reels sent to @chili.app (lib/instagram.ts).
 * - GET/POST /api/instagram/webhook: Meta's own calls. 404 while it's off.
 * - GET /native/instagram: whether it's on, whether you're connected, and the Reels waiting for their place.
 * - POST /native/instagram/link: a link that opens @chili.app's messages and connects you. DELETE disconnects you.
 * - POST /native/instagram/reels/:id/done: its place is saved, or you don't want it.
 */
export const instagramHook = Router();
export const instagramApi = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const linkTries = slidingWindow(30, 24 * 3_600_000, "instagram.linkTries");

instagramHook.get("/instagram/webhook", (req, res) => {
  if (!canVerify()) return res.status(404).end();
  if (req.query["hub.mode"] !== "subscribe" || !rightVerifyToken(req.query["hub.verify_token"])) return res.status(403).end();
  // Plain text, and only digits and letters: whatever is sent here is sent back.
  res.type("text/plain").send(String(req.query["hub.challenge"] ?? "").replace(/[^\w-]/g, "").slice(0, 200));
});

instagramHook.post("/instagram/webhook", async (req, res) => {
  if (!inboxOn()) return res.status(404).end();
  if (!signedByMeta((req as Request & { raw?: Buffer }).raw, req.get("x-hub-signature-256"))) return res.status(403).end();
  // Kept before Meta hears "got it": if saving fails it sends the same thing again.
  await takeIn(readDelivery(req.body), guideCities());
  res.status(200).end();
});

instagramApi.get("/instagram", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!inboxOn()) return res.json({ on: false, connected: false, reels: [] });
  const [links, reels] = await Promise.all([
    prisma.instagramLink.count({ where: { userId } }),
    prisma.sentReel.findMany({ where: { userId, doneAt: null }, orderBy: { createdAt: "desc" }, take: 200, select: { id: true, names: true, city: true, link: true, createdAt: true } }),
  ]);
  res.set("Cache-Control", "private, no-store").json({ on: true, connected: links > 0, reels });
});

instagramApi.post("/instagram/link", requireAuth, async (req, res) => {
  if (!inboxOn()) return res.status(404).json({ error: "This isn't ready yet. Try again later." });
  if (!linkTries.take(me(req).userId)) return res.status(429).json({ error: "That's a lot of tries for one day. Try again tomorrow." });
  res.json({ url: await connectLink(me(req).userId) });
});

instagramApi.delete("/instagram/link", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.$transaction([prisma.instagramLink.deleteMany({ where: { userId } }), prisma.instagramRef.deleteMany({ where: { userId } }), prisma.sentReel.deleteMany({ where: { userId } })]);
  res.status(204).end();
});

instagramApi.post("/instagram/reels/:id/done", requireAuth, async (req, res) => {
  // Kept as done for a month, so Meta sending the same message again doesn't bring it back.
  await prisma.sentReel.updateMany({ where: { id: String(req.params.id), userId: me(req).userId, doneAt: null }, data: { doneAt: new Date(), names: [], city: null, link: null } });
  res.status(204).end();
});
