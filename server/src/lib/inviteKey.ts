import crypto from "node:crypto";
import { env } from "../env.js";

/**
 * A short signature on someone's own invite link (Share invite), so opening it can make you friends after one
 * Accept. A friend code typed by hand carries no key and sends a request the owner has to say yes to.
 */
export function inviteKey(userId: string): string {
  return crypto.createHmac("sha256", env.jwtSecret).update(`invite:${userId}`).digest("base64url").slice(0, 16);
}

export function validInviteKey(userId: string, key: unknown): boolean {
  if (typeof key !== "string" || !/^[A-Za-z0-9_-]{16}$/.test(key)) return false;
  const want = Buffer.from(inviteKey(userId));
  const got = Buffer.from(key);
  return want.length === got.length && crypto.timingSafeEqual(want, got);
}
