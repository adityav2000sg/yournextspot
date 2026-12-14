import { Router, type Request } from "express";
import crypto from "node:crypto";
import { createRemoteJWKSet, jwtVerify } from "jose";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { notifyContactsJoined } from "../lib/contactsJoined.js";

/**
 * "Let friends find me by phone". The phone checks the number with Firebase Phone Auth (one SMS with a code),
 * then sends us the Firebase ID token. We verify it with Google's public keys and keep only a SHA-256 hash of the
 * E.164 number, so friends who have it in their contacts can find you. The number itself is never stored.
 *
 * Spend: every check sends one SMS. PHONE_VERIFY_DAILY_CAP (default 15) is checked before the phone may send one,
 * and each person gets 3 tries a day. Mounted under /native.
 */
export const phoneRouter = Router();

const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const firebaseJwks = createRemoteJWKSet(
  new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"),
);
export const phoneHash = (e164: string) => crypto.createHash("sha256").update(e164.replace(/[^+\d]/g, "")).digest("hex");
const today = () => new Date().toISOString().slice(0, 10);
const PER_PERSON_DAILY = 3;

/** Ask before sending a code: is there SMS allowance left today, for everyone and for you? */
phoneRouter.post("/me/phone/start", requireAuth, async (req, res) => {
  const day = today();
  const userId = me(req).userId;
  const mine = await prisma.aiUsage.upsert({
    where: { day_kind: { day, kind: `phone:${userId}` } },
    create: { day, kind: `phone:${userId}`, count: 1 },
    update: { count: { increment: 1 } },
  });
  if (mine.count > PER_PERSON_DAILY) {
    return res.status(429).json({ error: "That's a few codes today. Try again tomorrow; friends can still find you by your friend code." });
  }
  const all = await prisma.aiUsage.upsert({
    where: { day_kind: { day, kind: "phone_verify" } },
    create: { day, kind: "phone_verify", count: 1 },
    update: { count: { increment: 1 } },
  });
  if (all.count > env.phoneVerifyDailyCap) {
    return res.status(429).json({ error: "We've sent all of today's codes. Try again tomorrow; friends can still find you by email or your friend code." });
  }
  res.json({ ok: true });
});

/** The phone confirmed the code with Firebase; prove it with the ID token and keep the hash. */
phoneRouter.post("/me/phone", requireAuth, async (req, res) => {
  const token = typeof req.body?.idToken === "string" ? req.body.idToken : "";
  if (token.length < 20) return res.status(400).json({ error: "Missing the phone check." });
  let phone: string | undefined;
  try {
    const { payload } = await jwtVerify(token, firebaseJwks, {
      issuer: `https://securetoken.google.com/${env.firebaseProjectId}`,
      audience: env.firebaseProjectId,
    });
    phone = typeof payload.phone_number === "string" ? payload.phone_number : undefined;
  } catch {
    return res.status(401).json({ error: "That code couldn't be confirmed. Try again." });
  }
  if (!phone || !/^\+\d{7,15}$/.test(phone)) return res.status(400).json({ error: "That number couldn't be confirmed." });
  const hash = phoneHash(phone);
  const userId = me(req).userId;
  // A number belongs to one person: if it moved to a new account, the old one lets go of it.
  await prisma.user.updateMany({ where: { phoneHash: hash, id: { not: userId } }, data: { phoneHash: null, phoneVerifiedAt: null } });
  await prisma.user.update({ where: { id: userId }, data: { phoneHash: hash, phoneVerifiedAt: new Date() } });
  void notifyContactsJoined(userId);
  res.json({ ok: true, last4: phone.slice(-4) });
});

phoneRouter.delete("/me/phone", requireAuth, async (req, res) => {
  await prisma.user.update({ where: { id: me(req).userId }, data: { phoneHash: null, phoneVerifiedAt: null } });
  res.status(204).end();
});
