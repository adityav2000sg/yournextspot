import { Router } from "express";
import { z } from "zod";
import type { AuthPayload } from "../lib/auth.js";
import { requireAuth } from "../lib/auth.js";
import { prisma } from "../prisma.js";
import {
  ensureDefaultLockers,
  getDefaultLockerId,
  serializeLockerDetail,
  serializeLockerSummary,
  serializeVisit,
  serializeVisitWithSpot,
} from "../lib/lockers.js";

export const lockersRouter = Router();

const lockerSchema = z.object({
  name: z.string().trim().min(1).max(48),
  description: z.string().trim().max(180).optional().nullable(),
});

const saveToLockersSchema = z.object({
  lockerIds: z.array(z.string()).optional().default([]),
  newLockerName: z.string().trim().min(1).max(48).optional(),
  newLockerDescription: z.string().trim().max(180).optional(),
});

const visitSchema = z.object({
  visitDate: z.string().min(4),
  rating: z.number().min(1).max(10).nullable(),
  note: z.string().trim().max(500).optional().nullable(),
  favoriteItem: z.string().trim().max(120).optional().nullable(),
  companion: z.string().trim().max(120).optional().nullable(),
  wouldReturn: z.boolean().nullable(),
});

const photoList = z.array(z.string().max(800000).regex(/^data:image\/jpeg;base64,\/9j\/[A-Za-z0-9+/=]+$/)).max(3);
const passportPlace = z.object({
    slug: z.string().min(1).max(200).nullable(),
    googlePlaceId: z.string().regex(/^[\w-]{5,260}$/).optional().nullable(),
    name: z.string().trim().min(1).max(160),
    category: z.enum(["restaurant", "coffee", "bar"]),
    cuisine: z.string().trim().max(100).nullable(),
    area: z.string().trim().max(100).nullable(),
  });

function auth(req: Parameters<typeof requireAuth>[0]) {
  return (req as typeof req & { auth: AuthPayload }).auth;
}

async function savedSpotIds(userId: string) {
  const rows = await prisma.savedSpot.findMany({
    where: { userId },
    select: { spotId: true },
  });
  return new Set(rows.map((row) => row.spotId));
}

async function lockerWithItems(userId: string, lockerId: string) {
  return prisma.locker.findFirst({
    where: { id: lockerId, userId },
    include: {
      items: {
        orderBy: { createdAt: "desc" },
        include: { spot: { include: { reviews: true } } },
      },
    },
  });
}

// GET /api/lockers
lockersRouter.get("/lockers", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  await ensureDefaultLockers(userId);
  const [lockers, visitRows] = await Promise.all([
    prisma.locker.findMany({
      where: { userId },
      include: {
        items: {
          include: { spot: { include: { reviews: true } } },
        },
      },
      orderBy: [{ createdAt: "asc" }],
    }),
    prisma.visitEntry.findMany({ where: { userId }, select: { spotId: true } }),
  ]);
  const visited = new Set(visitRows.map((visit) => visit.spotId));
  res.json({
    lockers: lockers.map((locker) => ({
      ...serializeLockerSummary(locker),
      visitedCount: locker.items.filter((item) => visited.has(item.spotId)).length,
    })),
  });
});

// POST /api/lockers
lockersRouter.post("/lockers", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const parsed = lockerSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Enter a locker name." });

  try {
    const locker = await prisma.locker.create({
      data: {
        userId,
        name: parsed.data.name,
        description: parsed.data.description || null,
      },
      include: { items: { include: { spot: { include: { reviews: true } } } } },
    });
    res.status(201).json({ locker: serializeLockerSummary(locker) });
  } catch {
    res.status(409).json({ error: "You already have a locker with that name." });
  }
});

// GET /api/lockers/:lockerId
lockersRouter.get("/lockers/:lockerId", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const locker = await lockerWithItems(userId, req.params.lockerId);
  if (!locker) return res.status(404).json({ error: "Locker not found." });

  const visits = await prisma.visitEntry.findMany({
    where: { userId, spotId: { in: locker.items.map((item) => item.spotId) } },
    orderBy: { visitDate: "desc" },
  });
  const visitsBySpot = new Map<string, typeof visits>();
  for (const visit of visits) {
    if (visit.spotId) visitsBySpot.set(visit.spotId, [...(visitsBySpot.get(visit.spotId) ?? []), visit]);
  }

  res.json({
    locker: serializeLockerDetail(locker, await savedSpotIds(userId), visitsBySpot),
  });
});

// PATCH /api/lockers/:lockerId
lockersRouter.patch("/lockers/:lockerId", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const parsed = lockerSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Enter a locker name." });

  const existing = await prisma.locker.findFirst({
    where: { id: req.params.lockerId, userId },
    select: { id: true },
  });
  if (!existing) return res.status(404).json({ error: "Locker not found." });

  try {
    const locker = await prisma.locker.update({
      where: { id: req.params.lockerId },
      data: {
        name: parsed.data.name,
        description: parsed.data.description || null,
      },
      include: { items: { include: { spot: { include: { reviews: true } } } } },
    });
    res.json({ locker: serializeLockerSummary(locker) });
  } catch {
    res.status(409).json({ error: "You already have a locker with that name." });
  }
});

// DELETE /api/lockers/:lockerId
lockersRouter.delete("/lockers/:lockerId", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const existing = await prisma.locker.findFirst({
    where: { id: req.params.lockerId, userId },
    select: { id: true },
  });
  if (!existing) return res.status(404).json({ error: "Locker not found." });
  await prisma.locker.delete({ where: { id: req.params.lockerId } });
  res.status(204).end();
});

// POST /api/spots/:slug/save-to-lockers
lockersRouter.post("/spots/:slug/save-to-lockers", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const parsed = saveToLockersSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Choose a locker." });
  await ensureDefaultLockers(userId);

  const spot = await prisma.spot.findUnique({ where: { slug: req.params.slug } });
  if (!spot) return res.status(404).json({ error: "Spot not found." });

  const lockerIds = [...new Set(parsed.data.lockerIds)];
  if (parsed.data.newLockerName) {
    const locker = await prisma.locker.upsert({
      where: { userId_name: { userId, name: parsed.data.newLockerName } },
      update: {
        description: parsed.data.newLockerDescription || undefined,
      },
      create: {
        userId,
        name: parsed.data.newLockerName,
        description: parsed.data.newLockerDescription || null,
      },
      select: { id: true },
    });
    lockerIds.push(locker.id);
  }
  if (lockerIds.length === 0) lockerIds.push(await getDefaultLockerId(userId));

  const ownedLockers = await prisma.locker.findMany({
    where: { userId, id: { in: lockerIds } },
    select: { id: true },
  });
  if (ownedLockers.length === 0) return res.status(400).json({ error: "Choose a locker." });

  await prisma.$transaction(async (tx) => {
    await tx.savedSpot.upsert({
      where: { spotId_userId: { spotId: spot.id, userId } },
      update: {},
      create: { spotId: spot.id, userId },
    });
    for (const locker of ownedLockers) {
      await tx.lockerSpot.upsert({
        where: { lockerId_spotId: { lockerId: locker.id, spotId: spot.id } },
        update: {},
        create: { lockerId: locker.id, spotId: spot.id },
      });
    }
  });

  res.json({ saved: true, lockerIds: ownedLockers.map((locker) => locker.id) });
});

// DELETE /api/lockers/:lockerId/spots/:slug
lockersRouter.delete("/lockers/:lockerId/spots/:slug", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const locker = await prisma.locker.findFirst({
    where: { id: req.params.lockerId, userId },
    select: { id: true },
  });
  if (!locker) return res.status(404).json({ error: "Locker not found." });
  const spot = await prisma.spot.findUnique({ where: { slug: req.params.slug } });
  if (!spot) return res.status(404).json({ error: "Spot not found." });

  await prisma.lockerSpot.deleteMany({
    where: { lockerId: locker.id, spotId: spot.id },
  });

  const remaining = await prisma.lockerSpot.count({
    where: { spotId: spot.id, locker: { userId } },
  });
  if (remaining === 0) {
    await prisma.savedSpot.deleteMany({ where: { spotId: spot.id, userId } });
  }

  res.status(204).end();
});

// GET /api/spots/:slug/visits
lockersRouter.get("/spots/:slug/visits", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const spot = await prisma.spot.findUnique({ where: { slug: req.params.slug } });
  if (!spot) return res.status(404).json({ error: "Spot not found." });
  const visits = await prisma.visitEntry.findMany({
    where: { userId, spotId: spot.id },
    orderBy: { visitDate: "desc" },
  });
  res.json({ visits: visits.map(serializeVisit) });
});

// GET /api/visits
lockersRouter.get("/visits", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const visits = await prisma.visitEntry.findMany({
    where: { userId },
    include: { spot: true, _count: { select: { memoryPhotos: true } } },
    orderBy: { visitDate: "desc" },
  });
  res.json({ visits: visits.map(serializeVisitWithSpot) });
});

// POST /api/spots/:slug/visits
lockersRouter.post("/spots/:slug/visits", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const parsed = visitSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Complete the visit entry." });
  const spot = await prisma.spot.findUnique({ where: { slug: req.params.slug } });
  if (!spot) return res.status(404).json({ error: "Spot not found." });

  const visitDate = new Date(parsed.data.visitDate);
  if (Number.isNaN(visitDate.getTime())) {
    return res.status(400).json({ error: "Choose a valid visit date." });
  }

  const defaultLockerId = await getDefaultLockerId(userId);
  await prisma.$transaction(async (tx) => {
    await tx.savedSpot.upsert({
      where: { spotId_userId: { spotId: spot.id, userId } },
      update: {},
      create: { spotId: spot.id, userId },
    });
    await tx.lockerSpot.upsert({
      where: { lockerId_spotId: { lockerId: defaultLockerId, spotId: spot.id } },
      update: {},
      create: { lockerId: defaultLockerId, spotId: spot.id },
    });
  });

  const visit = await prisma.visitEntry.create({
    data: {
      userId,
      spotId: spot.id,
      visitDate,
      rating: parsed.data.rating,
      note: parsed.data.note || null,
      favoriteItem: parsed.data.favoriteItem || null,
      companion: parsed.data.companion || null,
      wouldReturn: parsed.data.wouldReturn,
    },
  });
  res.status(201).json({ visit: serializeVisit(visit) });
});

// PATCH /api/visits/:visitId
lockersRouter.patch("/visits/:visitId", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const parsed = visitSchema.extend({ photos: photoList.optional(), place: passportPlace.optional() }).safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Complete the visit entry." });
  const existing = await prisma.visitEntry.findFirst({
    where: { id: req.params.visitId, userId },
    select: { id: true, spotId: true },
  });
  if (!existing) return res.status(404).json({ error: "Visit entry not found." });
  const visitDate = new Date(parsed.data.visitDate);
  if (Number.isNaN(visitDate.getTime())) {
    return res.status(400).json({ error: "Choose a valid visit date." });
  }
  const visit = await prisma.visitEntry.update({
    where: { id: req.params.visitId },
    data: {
      ...(!existing.spotId && parsed.data.place ? {
        customName: parsed.data.place.name, customCategory: parsed.data.place.category,
        customArea: parsed.data.place.area, customCuisine: parsed.data.place.cuisine,
      } : {}),
      ...(parsed.data.photos ? { memoryPhotos: { deleteMany: {}, create: parsed.data.photos.map(photo => ({
        jpeg: Buffer.from(photo.split(",")[1], "base64"),
      })) } } : {}),
      visitDate,
      rating: parsed.data.rating,
      note: parsed.data.note || null,
      favoriteItem: parsed.data.favoriteItem || null,
      companion: parsed.data.companion || null,
      wouldReturn: parsed.data.wouldReturn,
    },
  });
  res.json({ visit: serializeVisit(visit) });
});

// DELETE /api/visits/:visitId
lockersRouter.delete("/visits/:visitId", requireAuth, async (req, res) => {
  const { userId } = auth(req);
  const existing = await prisma.visitEntry.findFirst({
    where: { id: req.params.visitId, userId },
    select: { id: true },
  });
  if (!existing) return res.status(404).json({ error: "Visit entry not found." });
  await prisma.visitEntry.delete({ where: { id: req.params.visitId } });
  res.status(204).end();
});

const stampSchema = visitSchema.extend({
  clientKey: z.string().uuid(),
  photos: photoList.default([]),
  place: passportPlace,
  visitDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
});

lockersRouter.post("/passport/visits", requireAuth, async (req, res) => {
  const parsed = stampSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Check the place and visit details." });
  const { clientKey, place, visitDate, photos, ...details } = parsed.data;
  const date = new Date(visitDate);
  const today = new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Singapore" }).format(new Date());
  if (!Number.isFinite(date.getTime()) || date.toISOString().slice(0, 10) !== visitDate || visitDate > today) {
    return res.status(400).json({ error: "Choose today or an earlier visit date." });
  }
  const { userId } = auth(req);
  const spot = place.slug ? await prisma.spot.findUnique({ where: { slug: place.slug } }) : null;
  if (place.slug && !spot) return res.status(404).json({ error: "This guide entry is unavailable." });
  // The client keeps its key across retries and device imports.
  const visit = await prisma.visitEntry.upsert({
    where: { userId_clientKey: { userId, clientKey } },
    create: {
      userId, clientKey, spotId: spot?.id, visitDate: date, ...details,
      googlePlaceId: spot ? null : place.googlePlaceId,
      memoryPhotos: { create: photos.map(photo => ({ jpeg: Buffer.from(photo.split(",")[1], "base64") })) },
      customName: spot ? null : place.name, customCategory: spot ? null : place.category,
      customArea: spot ? null : place.area, customCuisine: spot ? null : place.cuisine,
    },
    update: {},
    include: { spot: true, _count: { select: { memoryPhotos: true } } },
  });
  res.json({ visit: serializeVisitWithSpot(visit) });
});

lockersRouter.get("/visits/:visitId/memories", requireAuth, async (req, res) => {
  const photos = await prisma.visitMemoryPhoto.findMany({
    where: { visitId: req.params.visitId, visit: { userId: auth(req).userId } },
    orderBy: { id: "asc" },
    select: { jpeg: true },
  });
  res.set("Cache-Control", "private, no-store").json({
    photos: photos.map(p => "data:image/jpeg;base64," + Buffer.from(p.jpeg).toString("base64")),
  });
});
