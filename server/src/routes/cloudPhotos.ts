import { randomUUID } from "node:crypto";
import { Router, type Request } from "express";
import { z } from "zod";
import { hasR2 } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { downloadUrl, exists, removeObjects, uploadUrl } from "../lib/r2.js";
import { slidingWindow } from "../lib/rateLimit.js";

/**
 * Visit photos and videos tied to the account. The app asks for a signed upload URL, PUTs the image straight
 * to R2, then confirms. On a new phone it lists its photos and downloads them with signed URLs.
 * Mounted under /native.
 */
export const cloudPhotosRouter = Router();

const MAX_BYTES = 8 * 1024 * 1024;
const MAX_PER_VISIT = 12;
// Videos: the phone sends them as 720p HEVC, a minute at most, which is well under 60 MB. Three per visit, and about
// 3 GB per account, so storage stays a few cents a month per person.
const MAX_VIDEO_BYTES = 60 * 1024 * 1024;
const MAX_VIDEOS_PER_VISIT = 3;
const MAX_VIDEO_BYTES_PER_ACCOUNT = 3 * 1024 * 1024 * 1024;
// Storage is paid by the gigabyte, so one account can't fill the bucket: about 40 GB at most, far past any real log.
const MAX_PER_ACCOUNT = 5000;
const reservations = slidingWindow(300, 24 * 3_600_000, "cloudPhotos.reservations");
const types = {
  "image/jpeg": "jpg", "image/heic": "heic", "image/png": "png", "image/webp": "webp", "video/mp4": "mp4", "video/quicktime": "mov",
} as const;
const isVideo = (t: string) => t.startsWith("video/");
const limitFor = (t: string) => (isVideo(t) ? MAX_VIDEO_BYTES : MAX_BYTES);

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}

// Only for this router's own paths: a bare use() would also catch every other /native request that falls through.
cloudPhotosRouter.use(["/visits/:clientKey/photos", "/photos"], (_req, res, next) => {
  if (!hasR2) return res.status(503).json({ error: "Photo backup isn't switched on yet.", code: "photos_off" });
  next();
});

const startSchema = z.object({
  contentType: z.enum(Object.keys(types) as [keyof typeof types, ...(keyof typeof types)[]]),
  bytes: z.number().int().min(1).max(MAX_VIDEO_BYTES),
  position: z.number().int().min(0).max(99).default(0),
});

/** Step 1: reserve a photo and get a 15-minute upload URL. */
cloudPhotosRouter.post("/visits/:clientKey/photos", requireAuth, async (req, res) => {
  const clientKey = z.string().min(6).max(80).safeParse(req.params.clientKey);
  const body = startSchema.safeParse(req.body);
  if (!clientKey.success || !body.success) return res.status(400).json({ error: "Use a JPG, HEIC, PNG or WebP under 8 MB, or an MP4 or MOV video under 60 MB." });
  const video = isVideo(body.data.contentType);
  if (body.data.bytes > limitFor(body.data.contentType)) return res.status(400).json({ error: video ? "That video is over 60 MB." : "That photo is over 8 MB." });
  const userId = me(req).userId;
  if (!reservations.take(userId)) return res.status(429).json({ error: "That's a lot of photos for one day. The rest back up tomorrow." });
  const onVisit = { userId, visitClientKey: clientKey.data, uploaded: true };
  const [videos, count, total] = await Promise.all([
    prisma.cloudPhoto.count({ where: { ...onVisit, contentType: { startsWith: "video/" } } }),
    prisma.cloudPhoto.count({ where: onVisit }),
    prisma.cloudPhoto.count({ where: { userId, uploaded: true } }),
  ]);
  if (total >= MAX_PER_ACCOUNT) return res.status(409).json({ error: "Your photo backup is full." });
  if (video) {
    if (videos >= MAX_VIDEOS_PER_VISIT) return res.status(409).json({ error: `Up to ${MAX_VIDEOS_PER_VISIT} videos per visit.` });
    const used = await prisma.cloudPhoto.aggregate({ where: { userId, uploaded: true, contentType: { startsWith: "video/" } }, _sum: { bytes: true } });
    if ((used._sum.bytes ?? 0) + body.data.bytes > MAX_VIDEO_BYTES_PER_ACCOUNT) return res.status(409).json({ error: "Your video backup is full." });
  } else if (count - videos >= MAX_PER_VISIT) {
    return res.status(409).json({ error: `Up to ${MAX_PER_VISIT} photos per visit.` });
  }

  const objectKey = `u/${userId}/${randomUUID()}.${types[body.data.contentType]}`;
  const photo = await prisma.cloudPhoto.create({
    data: { userId, visitClientKey: clientKey.data, objectKey, contentType: body.data.contentType, bytes: body.data.bytes, position: body.data.position },
  });
  res.json({
    photo: { id: photo.id },
    upload: { url: await uploadUrl(objectKey, body.data.contentType, body.data.bytes), method: "PUT", headers: { "Content-Type": body.data.contentType } },
  });
});

/** Step 2: the app says the PUT finished; we check R2 really has it. */
cloudPhotosRouter.post("/photos/:id/done", requireAuth, async (req, res) => {
  const photo = await prisma.cloudPhoto.findFirst({ where: { id: req.params.id, userId: me(req).userId } });
  if (!photo) return res.status(404).json({ error: "Photo not found." });
  const size = await exists(photo.objectKey);
  if (size === null) return res.status(409).json({ error: "Upload didn't arrive. Try again." });
  // The signed link names a size, but check: anything over the limit is removed, not kept.
  if (size > limitFor(photo.contentType)) {
    await prisma.cloudPhoto.delete({ where: { id: photo.id } });
    await removeObjects([photo.objectKey]);
    return res.status(413).json({ error: isVideo(photo.contentType) ? "That video is over 60 MB." : "That photo is over 8 MB." });
  }
  await prisma.cloudPhoto.update({ where: { id: photo.id }, data: { uploaded: true, bytes: size || photo.bytes } });
  res.json({
    photo: {
      id: photo.id, clientKey: photo.visitClientKey, position: photo.position, contentType: photo.contentType,
      kind: isVideo(photo.contentType) ? "video" : "photo", url: await downloadUrl(photo.objectKey),
    },
  });
});

/** Every uploaded photo on the account (optionally for one visit), with 1-hour download URLs. */
cloudPhotosRouter.get("/photos", requireAuth, async (req, res) => {
  const clientKey = typeof req.query.clientKey === "string" ? req.query.clientKey : undefined;
  const photos = await prisma.cloudPhoto.findMany({
    where: { userId: me(req).userId, uploaded: true, ...(clientKey ? { visitClientKey: clientKey } : {}) },
    orderBy: [{ visitClientKey: "asc" }, { position: "asc" }, { createdAt: "asc" }],
  });
  res.json({
    photos: await Promise.all(photos.map(async (p) => ({
      id: p.id, clientKey: p.visitClientKey, position: p.position, bytes: p.bytes, createdAt: p.createdAt, url: await downloadUrl(p.objectKey),
      contentType: p.contentType, kind: isVideo(p.contentType) ? "video" : "photo",
    }))),
  });
});

cloudPhotosRouter.delete("/photos/:id", requireAuth, async (req, res) => {
  const photo = await prisma.cloudPhoto.findFirst({ where: { id: req.params.id, userId: me(req).userId } });
  if (photo) {
    await prisma.cloudPhoto.delete({ where: { id: photo.id } });
    await removeObjects([photo.objectKey]);
  }
  res.status(204).end();
});

/** Used when a visit or the whole account goes. */
export async function deleteCloudPhotos(where: { userId: string; visitClientKey?: string }) {
  const photos = await prisma.cloudPhoto.findMany({ where, select: { id: true, objectKey: true } });
  if (photos.length === 0) return;
  await prisma.cloudPhoto.deleteMany({ where: { id: { in: photos.map((p) => p.id) } } });
  await removeObjects(photos.map((p) => p.objectKey));
}
