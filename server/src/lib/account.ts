import fs from "node:fs/promises";
import path from "node:path";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { forgetAccount } from "./auth.js";
import { forgetTakenDown } from "./kept.js";
import { tidyCrewChats } from "./chats.js";
import { forgetReporter } from "./moderation.js";
import { removePrefix } from "./r2.js";
import { deleteCloudPhotos } from "../routes/cloudPhotos.js";
import { dropIfEmpty } from "../routes/outings.js";

/**
 * Permanently deletes an account and what's attached to it: visit photos in R2 (the rows, then everything under
 * the account's folder, so unconfirmed uploads go too), web-app spot photos on disk, reviews, and the user row,
 * which cascades visits, lists, friendships and blocks. Reports other people made about this account are kept
 * (their link to it is cleared), and so are the ones they made, without their name or what they wrote.
 * Whatever an editor is keeping for the police stays too (lib/kept.ts). Used by the app's and the web's Delete account.
 */
export async function deleteAccount(userId: string) {
  if (!userId) throw new Error("deleteAccount needs a user id");
  const who = await prisma.user.findUnique({ where: { id: userId }, select: { email: true } });
  const crews = await prisma.crewMember.findMany({ where: { userId }, select: { crewId: true } });
  const spotPhotos = await prisma.spotPhoto.findMany({ where: { userId }, select: { imageUrl: true } });
  // Shared visits they were in: their record and photos go, the others keep theirs, and any left empty go too.
  const outings = await prisma.outingMember.findMany({ where: { userId }, select: { outingId: true } });
  await deleteCloudPhotos({ userId });
  // Their chats go whole: with one person gone, nobody can open the room, so what the other wrote would sit there unseen.
  // Words that were reported stay on the report.
  const rooms = await prisma.chatSeat.findMany({ where: { userId }, select: { roomId: true } });
  await forgetReporter(userId);
  await forgetTakenDown(userId);
  await prisma.$transaction([
    prisma.chatRoom.deleteMany({ where: { id: { in: rooms.map((r) => r.roomId) }, pairKey: { not: null } } }),
    prisma.review.deleteMany({ where: { userId } }),
    prisma.spotPhoto.deleteMany({ where: { userId } }),
    prisma.user.deleteMany({ where: { id: userId } }),   // deleteMany: a second tap finds nothing and doesn't throw
  ]);
  forgetAccount(userId);
  // A crew's chat goes on without them, and without what they said.
  await tidyCrewChats(rooms.map((r) => r.roomId));
  await dropIfEmpty(outings.map((o) => o.outingId));
  await prisma.outing.updateMany({ where: { creatorId: userId }, data: { creatorId: null } });
  await prisma.outing.updateMany({ where: { editedById: userId }, data: { editedById: null, editedAt: null } });
  await prisma.outingMember.updateMany({ where: { invitedById: userId }, data: { invitedById: null } });
  await prisma.tabMark.updateMany({ where: { byId: userId }, data: { byId: null } });
  // A crew keeps its places without who added them, and goes once nobody's left in it.
  await prisma.crewPlace.updateMany({ where: { addedById: userId }, data: { addedById: null } });
  await prisma.crew.deleteMany({ where: { id: { in: crews.map((c) => c.crewId) }, members: { none: {} } } });
  // Sign-in codes, and today's counts kept under their id.
  if (who) await prisma.otpCode.deleteMany({ where: { email: who.email } });
  await prisma.aiUsage.deleteMany({ where: { kind: { contains: userId } } });
  await prisma.rateHit.deleteMany({ where: { key: { contains: userId } } });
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
