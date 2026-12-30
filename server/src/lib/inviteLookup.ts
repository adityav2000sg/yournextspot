import { prisma } from "../prisma.js";
import { slidingWindow } from "./rateLimit.js";

/**
 * Who owns an invite code, for the invite page and the app's first screen ("Anousha saved you a seat").
 * Both name the owner, so wrong codes are counted per IP across both: without that, either would be a free way
 * to find working codes. Link previews (WhatsApp, iMessage) only open real codes, so they never count.
 */
export const inviteMisses = slidingWindow(30, 3_600_000, "inviteLookup.inviteMisses");

export function cleanInviteCode(raw: string): string {
  return raw.replace(/[^A-Za-z0-9]/g, "").slice(0, 14).toUpperCase();
}

export function firstNameOf(displayName: string | null | undefined): string | null {
  return displayName?.trim().split(/\s+/)[0] || null;
}

/** The code's owner, or null for an unknown code or an IP that has guessed wrong too often. */
export async function findInviter(code: string, ip: string): Promise<{ id: string; displayName: string | null } | null> {
  const inviter = code && inviteMisses.allowed(ip)
    ? await prisma.user.findFirst({ where: { bannedAt: null, OR: [{ friendCode: code }, { inviteCode: code }] }, select: { id: true, displayName: true } }).catch(() => null)
    : null;
  if (!inviter) inviteMisses.hit(ip);
  return inviter;
}
