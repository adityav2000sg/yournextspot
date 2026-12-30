import { hasR2 } from "../env.js";
import { prisma } from "../prisma.js";
import { closeness } from "./follows.js";
import { downloadUrl } from "./r2.js";
import { sealedFor } from "./sealed.js";
import { mutedIds } from "./social.js";

/**
 * The picture on an alert about a friend's visit: the first photo on it, if this person may see it. Stricter than
 * the visit page, because an alert can be read over a shoulder: accepted friends only (never a follower or a
 * stranger), the friend shares visits and photos, not "Just me", nobody blocked, banned or muted, no verdict still
 * sealed for them, and no open report. Anything else, or any doubt, is null and the alert goes out as words alone.
 */
const MAX_BYTES = 3 * 1024 * 1024;

/** Where the picture is kept, never sent or logged. */
export async function alertPhotoKey(viewerId: string, visitId: string): Promise<string | null> {
  const v = await prisma.visitEntry.findFirst({
    where: {
      id: visitId, verdict: { not: null }, justMe: false, clientKey: { not: null }, NOT: sealedFor(viewerId),
      user: { shareVisits: true, sharePhotos: true, bannedAt: null },
      reports: { none: { status: "open", commentId: null } },
    },
    select: { userId: true, clientKey: true },
  });
  if (!v || (await closeness(viewerId, v.userId)) !== "friend" || (await mutedIds(viewerId)).has(v.userId)) return null;
  // JPEG is what every phone sends. A phone has little memory while an alert arrives, so nothing big or unusual.
  const photo = await prisma.cloudPhoto.findFirst({
    where: { userId: v.userId, visitClientKey: v.clientKey!, uploaded: true, contentType: "image/jpeg", bytes: { lte: MAX_BYTES } },
    orderBy: [{ position: "asc" }, { createdAt: "asc" }],
    select: { objectKey: true },
  });
  return photo?.objectKey ?? null;
}

/** A link to it that works for an hour. It opens the photo for whoever holds it, so never log it. Never throws. */
export async function alertPhoto(viewerId: string, visitId: string): Promise<string | null> {
  if (!hasR2) return null;
  try {
    const key = await alertPhotoKey(viewerId, visitId);
    return key ? await downloadUrl(key) : null;
  } catch {
    console.warn("No picture on an alert: it couldn't be looked up.");
    return null;
  }
}
