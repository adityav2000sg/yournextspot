import fs from "node:fs/promises";
import path from "node:path";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { forgetAccount } from "./auth.js";
import { removePrefix } from "./r2.js";
import { deleteCloudPhotos } from "../routes/cloudPhotos.js";
import { dropIfEmpty } from "../routes/outings.js";

/**
 * Permanently deletes an account and what's attached to it: visit photos in R2 (the rows, then everything under
 * the account's folder, so unconfirmed uploads go too), web-app spot photos on disk, reviews, and the user row,
 * which cascades visits, lists, friendships and blocks. Reports other people made about this account are kept
 * (their link to it is cleared). Used by the app's and the web's Delete account.
 */
export async function deleteAccount(userId: string) {
  if (!userId) throw new Error("deleteAccount needs a user id");
  const spotPhotos = await prisma.spotPhoto.findMany({ where: { userId }, select: { imageUrl: true } });
  // Shared visits they were in: their record and photos go, the others keep theirs, and any left empty go too.
  const outings = await prisma.outingMember.findMany({ where: { userId }, select: { outingId: true } });
  await deleteCloudPhotos({ userId });
  await prisma.$transaction([
    prisma.review.deleteMany({ where: { userId } }),
    prisma.spotPhoto.deleteMany({ where: { userId } }),
    prisma.user.deleteMany({ where: { id: userId } }),   // deleteMany: a second tap finds nothing and doesn't throw
  ]);
  forgetAccount(userId);
  await dropIfEmpty(outings.map((o) => o.outingId));
  await prisma.outing.updateMany({ where: { creatorId: userId }, data: { creatorId: null } });
  await prisma.outing.updateMany({ where: { editedById: userId }, data: { editedById: null, editedAt: null } });
  // Guest links they sent stop working; links they opened forget who opened them.
  await prisma.outingGuest.deleteMany({ where: { invitedById: userId } });
  await prisma.outingGuest.updateMany({ where: { claimedById: userId }, data: { claimedById: null } });
  // Crash reports stay (they're about the app, not the person) but forget whose phone sent them; people they
  // brought in no longer point back at them.
  await prisma.appDiagnostic.updateMany({ where: { userId }, data: { userId: null } });
  await prisma.user.updateMany({ where: { sourceRef: userId }, data: { sourceRef: null } });
  // Mutes and Activity entries either way.
  await prisma.friendMute.deleteMany({ where: { OR: [{ userId }, { mutedId: userId }] } });
  await prisma.activityNote.deleteMany({ where: { OR: [{ userId }, { byId: userId }] } });
  // Same layout as cloudPhotos.ts: u/<userId>/<uuid>.<ext>
  await removePrefix(`u/${userId}/`);
  await Promise.all(spotPhotos.map(async ({ imageUrl }) => {
    const fileName = path.basename(new URL(imageUrl, "http://local").pathname);
    try {
      await fs.unlink(path.join(env.uploadDir, fileName));
    } catch {
      // Missing files should not prevent account deletion.
    }
  }));
}
