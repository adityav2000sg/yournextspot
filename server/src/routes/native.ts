import { Router, type Request } from "express";
import { z } from "zod";
import crypto from "node:crypto";
import { createRemoteJWKSet, jwtVerify } from "jose";
import { Prisma } from "@prisma/client";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, signToken, type AuthPayload } from "../lib/auth.js";
import { deleteCloudPhotos } from "./cloudPhotos.js";

/**
 * API for the native SwiftUI app. Bearer-token auth (see lib/auth.ts).
 * Visit photos live in Cloudflare R2 (see cloudPhotos.ts), tied to the account.
 */
export const nativeRouter = Router();

const appleJwks = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"));
const googleJwks = createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}

function newInviteCode() {
  // 8 characters, no lookalikes (0/O, 1/I/L).
  const alphabet = "23456789ABCDEFGHJKMNPQRSTUVWXYZ";
  const bytes = crypto.randomBytes(8);
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("");
}

async function ensureInviteCode(userId: string) {
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId } });
  if (user.inviteCode) return user;
  for (let i = 0; i < 5; i++) {
    try {
      return await prisma.user.update({ where: { id: userId }, data: { inviteCode: newInviteCode() } });
    } catch (e) {
      if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
    }
  }
  throw new Error("Could not create an invite code.");
}

function serializeMe(user: { id: string; email: string; displayName: string | null; inviteCode: string | null; shareVisits: boolean; homeCity: string | null; avatarAt?: Date | null; createdAt: Date }) {
  return {
    id: user.id,
    email: user.email.endsWith("@users.yournextspot.app") ? null : user.email,
    displayName: user.displayName,
    inviteCode: user.inviteCode,
    inviteUrl: user.inviteCode ? `${env.publicWebBase}/invite/${user.inviteCode}` : null,
    shareVisits: user.shareVisits,
    homeCity: user.homeCity,
    avatarVersion: user.avatarAt ? user.avatarAt.getTime() : null,
    memberSince: user.createdAt,
    // Editors can hand-pick venue cover photos for everyone (see placePhotos.ts).
    admin: env.adminEmails.includes(user.email.toLowerCase()),
  };
}

async function signInWith(provider: "apple" | "google", sub: string, email: string | undefined, name: string | undefined) {
  const subField = provider === "apple" ? "appleSub" : "googleSub";
  let user = await prisma.user.findFirst({ where: { [subField]: sub } });
  if (!user && email) {
    // Same email as an existing account (for example from the web app): link it.
    user = await prisma.user.findUnique({ where: { email: email.toLowerCase() } });
    if (user) user = await prisma.user.update({ where: { id: user.id }, data: { [subField]: sub } });
  }
  if (!user) {
    user = await prisma.user.create({
      data: {
        email: (email ?? `${provider}-${sub}@users.yournextspot.app`).toLowerCase(),
        displayName: name?.trim() || email?.split("@")[0] || null,
        [subField]: sub,
      },
    });
  } else if (!user.displayName && name?.trim()) {
    user = await prisma.user.update({ where: { id: user.id }, data: { displayName: name.trim() } });
  }
  user = await ensureInviteCode(user.id);
  const token = signToken({ userId: user.id, email: user.email }, "180d");
  return { token, user: serializeMe(user) };
}

// ---------- Auth ----------

nativeRouter.post("/auth/apple", async (req, res) => {
  const body = z.object({ identityToken: z.string().min(20), fullName: z.string().max(80).optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Missing Apple sign-in token." });
  try {
    const { payload } = await jwtVerify(body.data.identityToken, appleJwks, {
      issuer: "https://appleid.apple.com",
      audience: env.appleBundleIds,
    });
    if (!payload.sub) throw new Error("no sub");
    const email = typeof payload.email === "string" ? payload.email : undefined;
    res.json(await signInWith("apple", payload.sub, email, body.data.fullName));
  } catch {
    res.status(401).json({ error: "Apple sign-in could not be verified. Try again." });
  }
});

nativeRouter.post("/auth/google", async (req, res) => {
  const body = z.object({ idToken: z.string().min(20) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Missing Google sign-in token." });
  if (env.googleClientIds.length === 0) return res.status(503).json({ error: "Google sign-in isn't switched on yet." });
  try {
    const { payload } = await jwtVerify(body.data.idToken, googleJwks, {
      issuer: ["https://accounts.google.com", "accounts.google.com"],
      audience: env.googleClientIds,
    });
    if (!payload.sub) throw new Error("no sub");
    const email = payload.email_verified ? (payload.email as string | undefined) : undefined;
    res.json(await signInWith("google", payload.sub, email, payload.name as string | undefined));
  } catch {
    res.status(401).json({ error: "Google sign-in could not be verified. Try again." });
  }
});

// Development and automated tests only. Never enabled in production.
nativeRouter.post("/auth/dev", async (req, res) => {
  if (env.isProd) return res.status(404).end();
  const name = z.string().min(1).max(40).safeParse(req.body?.name);
  if (!name.success) return res.status(400).json({ error: "name required" });
  res.json(await signInWith("apple", `dev-${name.data.toLowerCase()}`, undefined, name.data));
});

// ---------- Profile ----------

nativeRouter.get("/me", requireAuth, async (req, res) => {
  const user = await prisma.user.findUnique({ where: { id: me(req).userId } });
  if (!user) return res.status(401).json({ error: "Account not found." });
  res.json({ user: serializeMe(await ensureInviteCode(user.id)) });
});

nativeRouter.patch("/me", requireAuth, async (req, res) => {
  const body = z.object({
    displayName: z.string().trim().min(1).max(40).optional(),
    shareVisits: z.boolean().optional(),
    homeCity: z.string().trim().max(80).nullable().optional(),
  }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check your profile details." });
  const user = await prisma.user.update({ where: { id: me(req).userId }, data: body.data });
  res.json({ user: serializeMe(user) });
});

// ---------- Profile photo ----------
// A square JPEG the phone has already shrunk (about 400 px). Only you and your friends can load it.

const MAX_AVATAR = 300_000;

nativeRouter.put("/me/avatar", requireAuth, async (req, res) => {
  const b64 = z.string().min(100).max(MAX_AVATAR * 2).safeParse(req.body?.jpeg);
  if (!b64.success) return res.status(400).json({ error: "That photo is too big. Try another." });
  const data = Buffer.from(b64.data, "base64");
  if (data.length > MAX_AVATAR || data[0] !== 0xff || data[1] !== 0xd8) return res.status(400).json({ error: "That photo didn't come through. Try another." });
  const userId = me(req).userId;
  await prisma.avatar.upsert({ where: { userId }, create: { userId, data }, update: { data } });
  const user = await prisma.user.update({ where: { id: userId }, data: { avatarAt: new Date() } });
  res.json({ user: serializeMe(user) });
});

nativeRouter.delete("/me/avatar", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.avatar.deleteMany({ where: { userId } });
  const user = await prisma.user.update({ where: { id: userId }, data: { avatarAt: null } });
  res.json({ user: serializeMe(user) });
});

nativeRouter.get("/avatar/:userId", requireAuth, async (req, res) => {
  const viewer = me(req).userId;
  const owner = String(req.params.userId);
  if (owner !== viewer) {
    if ((await blockedIds(viewer)).has(owner)) return res.status(404).end();
    const friends = await prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: viewer, addresseeId: owner }, { requesterId: owner, addresseeId: viewer }] },
    });
    if (!friends) return res.status(404).end();
  }
  const row = await prisma.avatar.findUnique({ where: { userId: owner } });
  if (!row) return res.status(404).end();
  res.set("Content-Type", "image/jpeg").set("Cache-Control", "private, max-age=86400").send(Buffer.from(row.data));
});

/** Permanently deletes the account and everything attached to it. */
nativeRouter.delete("/me", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await deleteCloudPhotos({ userId });
  await prisma.$transaction([
    prisma.review.deleteMany({ where: { userId } }),
    prisma.spotPhoto.deleteMany({ where: { userId } }),
    prisma.user.delete({ where: { id: userId } }), // cascades visits, lists, friendships, blocks, reports
  ]);
  res.status(204).end();
});

// ---------- Visits ----------

const placeSchema = z.object({
  key: z.string().min(1).max(200),
  name: z.string().trim().min(1).max(160),
  experience: z.enum(["restaurant", "coffee", "bar"]),
  cuisine: z.string().trim().max(100).nullable().optional(),
  area: z.string().trim().max(100).nullable().optional(),
  city: z.string().trim().max(100).nullable().optional(),
  country: z.string().trim().max(3).nullable().optional(),
  lat: z.number().min(-90).max(90).nullable().optional(),
  lng: z.number().min(-180).max(180).nullable().optional(),
  applePlaceId: z.string().max(260).nullable().optional(),
});

const visitSchema = z.object({
  place: placeSchema,
  visitDate: z.string().datetime({ offset: true }).or(z.string().regex(/^\d{4}-\d{2}-\d{2}$/)),
  verdict: z.number().int().min(1).max(5),
  rank: z.number().int().min(1).max(100000).nullable().optional(),
  moment: z.string().max(40).nullable().optional(),
  vibes: z.array(z.string().max(40)).max(20).default([]),
  answers: z.record(z.string().max(60), z.string().max(300)).default({}),
  withNames: z.array(z.string().max(60)).max(20).default([]),
  note: z.string().max(2000).nullable().optional(),
});

function serializeVisit(v: Prisma.VisitEntryGetPayload<object>) {
  return {
    id: v.id,
    clientKey: v.clientKey,
    place: {
      key: v.applePlaceId ?? v.googlePlaceId ?? v.customName ?? v.id,
      name: v.customName,
      experience: v.customCategory,
      cuisine: v.customCuisine,
      area: v.customArea,
      city: v.city,
      country: v.country,
      lat: v.lat,
      lng: v.lng,
      applePlaceId: v.applePlaceId,
    },
    visitDate: v.visitDate,
    verdict: v.verdict,
    rank: v.rank,
    moment: v.moment,
    vibes: v.vibes,
    answers: v.answers ?? {},
    withNames: v.withNames,
    note: v.note,
    updatedAt: v.updatedAt,
  };
}

nativeRouter.get("/visits", requireAuth, async (req, res) => {
  const visits = await prisma.visitEntry.findMany({
    where: { userId: me(req).userId, verdict: { not: null } },
    orderBy: { visitDate: "desc" },
  });
  res.json({ visits: visits.map(serializeVisit) });
});

/** Idempotent: the app retries with the same clientKey after being offline. */
nativeRouter.put("/visits/:clientKey", requireAuth, async (req, res) => {
  const clientKey = z.string().min(6).max(80).safeParse(req.params.clientKey);
  const body = visitSchema.safeParse(req.body);
  if (!clientKey.success || !body.success) return res.status(400).json({ error: "Check the visit details." });
  const userId = me(req).userId;
  const { place, visitDate, ...rest } = body.data;
  const data = {
    visitDate: new Date(visitDate),
    verdict: rest.verdict,
    rating: rest.verdict * 2,
    wouldReturn: rest.verdict >= 4,
    rank: rest.rank ?? null,
    moment: rest.moment ?? null,
    vibes: rest.vibes,
    answers: rest.answers,
    withNames: rest.withNames,
    note: rest.note ?? null,
    customName: place.name,
    customCategory: place.experience,
    customCuisine: place.cuisine ?? null,
    customArea: place.area ?? null,
    city: place.city ?? null,
    country: place.country ?? null,
    lat: place.lat ?? null,
    lng: place.lng ?? null,
    applePlaceId: place.applePlaceId ?? place.key,
  };
  const visit = await prisma.visitEntry.upsert({
    where: { userId_clientKey: { userId, clientKey: clientKey.data } },
    create: { userId, clientKey: clientKey.data, ...data },
    update: data,
  });
  res.json({ visit: serializeVisit(visit) });
});

nativeRouter.delete("/visits/:clientKey", requireAuth, async (req, res) => {
  await prisma.visitEntry.deleteMany({ where: { userId: me(req).userId, clientKey: req.params.clientKey } });
  await deleteCloudPhotos({ userId: me(req).userId, visitClientKey: req.params.clientKey });
  res.status(204).end();
});

// ---------- Lists ----------

const listSchema = z.object({
  name: z.string().trim().min(1).max(48),
  emoji: z.string().max(16).nullable().optional(),
  items: z.array(z.object({ placeKey: z.string().min(1).max(200), place: placeSchema })).max(500),
});

nativeRouter.get("/lists", requireAuth, async (req, res) => {
  const lists = await prisma.placeList.findMany({
    where: { userId: me(req).userId },
    orderBy: { createdAt: "asc" },
    include: { items: { orderBy: { createdAt: "asc" } } },
  });
  res.json({
    lists: lists.map((l) => ({
      clientKey: l.clientKey, name: l.name, emoji: l.emoji,
      items: l.items.map((i) => ({ placeKey: i.placeKey, place: i.place })),
    })),
  });
});

nativeRouter.put("/lists/:clientKey", requireAuth, async (req, res) => {
  const body = listSchema.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check the list details." });
  const userId = me(req).userId;
  const clientKey = req.params.clientKey.slice(0, 80);
  const list = await prisma.$transaction(async (tx) => {
    const l = await tx.placeList.upsert({
      where: { userId_clientKey: { userId, clientKey } },
      create: { userId, clientKey, name: body.data.name, emoji: body.data.emoji ?? null },
      update: { name: body.data.name, emoji: body.data.emoji ?? null },
    });
    await tx.placeListItem.deleteMany({ where: { listId: l.id } });
    if (body.data.items.length) {
      await tx.placeListItem.createMany({
        data: body.data.items.map((i) => ({ listId: l.id, placeKey: i.placeKey, place: i.place })),
        skipDuplicates: true,
      });
    }
    return l;
  });
  res.json({ clientKey: list.clientKey });
});

nativeRouter.delete("/lists/:clientKey", requireAuth, async (req, res) => {
  await prisma.placeList.deleteMany({ where: { userId: me(req).userId, clientKey: req.params.clientKey } });
  res.status(204).end();
});

// ---------- Friends ----------

async function blockedIds(userId: string) {
  const rows = await prisma.blockedUser.findMany({
    where: { OR: [{ blockerId: userId }, { blockedId: userId }] },
  });
  return new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)));
}

function person(u: { id: string; displayName: string | null; avatarAt?: Date | null }) {
  return { id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null };
}

nativeRouter.get("/friends", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const blocked = await blockedIds(userId);
  const rows = await prisma.friendship.findMany({
    where: { OR: [{ requesterId: userId }, { addresseeId: userId }] },
    include: { requester: true, addressee: true },
    orderBy: { createdAt: "desc" },
  });
  const friends = [], incoming = [], outgoing = [];
  for (const r of rows) {
    const other = r.requesterId === userId ? r.addressee : r.requester;
    if (blocked.has(other.id)) continue;
    const entry = { ...person(other), since: r.createdAt };
    if (r.status === "accepted") friends.push(entry);
    else if (r.addresseeId === userId) incoming.push(entry);
    else outgoing.push(entry);
  }
  res.json({ friends, incoming, outgoing });
});

/** Opening someone's invite link makes you friends straight away: the link itself is their consent. */
nativeRouter.post("/friends/invite", requireAuth, async (req, res) => {
  const code = z.string().trim().toUpperCase().pipe(z.string().regex(/^[A-Z0-9]{6,12}$/)).safeParse(req.body?.code);
  if (!code.success) return res.status(400).json({ error: "That invite code doesn't look right." });
  const userId = me(req).userId;
  const inviter = await prisma.user.findUnique({ where: { inviteCode: code.data } });
  if (!inviter) return res.status(404).json({ error: "That invite has expired or doesn't exist." });
  if (inviter.id === userId) return res.status(400).json({ error: "That's your own invite. Send it to a friend." });
  if ((await blockedIds(userId)).has(inviter.id)) return res.status(404).json({ error: "That invite has expired or doesn't exist." });
  const existing = await prisma.friendship.findFirst({
    where: { OR: [{ requesterId: inviter.id, addresseeId: userId }, { requesterId: userId, addresseeId: inviter.id }] },
  });
  if (existing) {
    await prisma.friendship.update({ where: { id: existing.id }, data: { status: "accepted" } });
  } else {
    await prisma.friendship.create({ data: { requesterId: inviter.id, addresseeId: userId, status: "accepted" } });
  }
  res.json({ friend: person(inviter) });
});

nativeRouter.post("/friends/:userId/accept", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const r = await prisma.friendship.updateMany({
    where: { requesterId: req.params.userId, addresseeId: userId, status: "pending" },
    data: { status: "accepted" },
  });
  if (r.count === 0) return res.status(404).json({ error: "That request is no longer open." });
  res.status(204).end();
});

nativeRouter.delete("/friends/:userId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.friendship.deleteMany({
    where: { OR: [{ requesterId: userId, addresseeId: req.params.userId }, { requesterId: req.params.userId, addresseeId: userId }] },
  });
  res.status(204).end();
});

/** Friends' recent visits. Excludes anyone blocked either way and anyone who turned sharing off. */
nativeRouter.get("/feed", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const blocked = await blockedIds(userId);
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
    select: { requesterId: true, addresseeId: true },
  });
  const friendIds = rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)).filter((id) => !blocked.has(id));
  const before = typeof req.query.before === "string" ? new Date(req.query.before) : undefined;
  const visits = await prisma.visitEntry.findMany({
    where: {
      userId: { in: friendIds },
      user: { shareVisits: true },
      verdict: { not: null },
      ...(before && Number.isFinite(before.getTime()) ? { createdAt: { lt: before } } : {}),
    },
    include: { user: { select: { id: true, displayName: true, avatarAt: true } } },
    orderBy: { createdAt: "desc" },
    take: 40,
  });
  res.json({
    items: visits.map((v) => ({
      visitId: v.id,
      friend: person(v.user),
      place: serializeVisit(v).place,
      verdict: v.verdict,
      note: v.note,
      visitDate: v.visitDate,
      createdAt: v.createdAt,
    })),
  });
});

// ---------- Safety: report and block ----------

nativeRouter.post("/reports", requireAuth, async (req, res) => {
  const body = z.object({
    visitId: z.string().max(100).optional(),
    userId: z.string().max(100).optional(),
    reason: z.enum(["inappropriate", "spam", "harassment", "misleading", "other"]),
    details: z.string().trim().max(500).optional(),
  }).refine((b) => b.visitId || b.userId).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Choose a reason for this report." });
  const reporterId = me(req).userId;
  let reportedUserId = body.data.userId;
  if (body.data.visitId) {
    const v = await prisma.visitEntry.findUnique({ where: { id: body.data.visitId }, select: { userId: true } });
    if (!v) return res.status(404).json({ error: "That post is no longer available." });
    reportedUserId = v.userId;
  }
  if (reportedUserId === reporterId) return res.status(400).json({ error: "You can delete your own posts instead." });
  await prisma.contentReport.create({
    data: { reporterId, visitId: body.data.visitId ?? null, reportedUserId: reportedUserId ?? null, reason: body.data.reason, details: body.data.details ?? null },
  });
  res.status(201).json({ received: true });
});

nativeRouter.get("/blocks", requireAuth, async (req, res) => {
  const rows = await prisma.blockedUser.findMany({
    where: { blockerId: me(req).userId },
    include: { blocked: { select: { id: true, displayName: true, avatarAt: true } } },
  });
  res.json({ blocked: rows.map((r) => person(r.blocked)) });
});

nativeRouter.post("/blocks/:userId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = req.params.userId;
  if (other === userId) return res.status(400).json({ error: "You can't block yourself." });
  const exists = await prisma.user.findUnique({ where: { id: other }, select: { id: true } });
  if (!exists) return res.status(404).json({ error: "Person not found." });
  await prisma.$transaction([
    prisma.blockedUser.upsert({
      where: { blockerId_blockedId: { blockerId: userId, blockedId: other } },
      create: { blockerId: userId, blockedId: other },
      update: {},
    }),
    prisma.friendship.deleteMany({
      where: { OR: [{ requesterId: userId, addresseeId: other }, { requesterId: other, addresseeId: userId }] },
    }),
  ]);
  res.status(204).end();
});

nativeRouter.delete("/blocks/:userId", requireAuth, async (req, res) => {
  await prisma.blockedUser.deleteMany({ where: { blockerId: me(req).userId, blockedId: req.params.userId } });
  res.status(204).end();
});

// ---------- Place index: how many food and drink places a city has ----------

const inflight = new Map<string, Promise<unknown>>();

async function countFromOpenStreetMap(lat: number, lng: number, radiusM: number) {
  const around = `(around:${radiusM},${lat},${lng})`;
  const query = `[out:json][timeout:40];
nwr["amenity"~"^(restaurant|fast_food|food_court)$"]${around}->.r; .r out count;
nwr["amenity"="cafe"]${around}->.c; .c out count;
nwr["amenity"~"^(bar|pub|biergarten)$"]${around}->.b; .b out count;`;
  const res = await fetch("https://overpass-api.de/api/interpreter", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded", "User-Agent": "YourNextSpot/1.0" },
    body: new URLSearchParams({ data: query }),
    signal: AbortSignal.timeout(45_000),
  });
  if (!res.ok) throw new Error(`overpass ${res.status}`);
  const json = (await res.json()) as { elements: { type: string; tags: { total: string } }[] };
  const totals = json.elements.filter((e) => e.type === "count").map((e) => Number(e.tags.total));
  if (totals.length !== 3 || totals.some((n) => !Number.isFinite(n))) throw new Error("overpass shape");
  return { restaurant: totals[0], coffee: totals[1], bar: totals[2] };
}

nativeRouter.get("/index", requireAuth, async (req, res) => {
  const q = z.object({
    name: z.string().trim().min(1).max(80),
    lat: z.coerce.number().min(-90).max(90),
    lng: z.coerce.number().min(-180).max(180),
  }).safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "City name and location required." });
  const { name, lat, lng } = q.data;
  const key = `${name.toLowerCase()}|${lat.toFixed(1)}|${lng.toFixed(1)}`;
  const cached = await prisma.cityIndex.findUnique({ where: { key } });
  const fresh = cached && Date.now() - cached.updatedAt.getTime() < 30 * 24 * 3600 * 1000;
  if (fresh) return res.json({ index: cached });
  try {
    let job = inflight.get(key) as Promise<{ restaurant: number; coffee: number; bar: number }> | undefined;
    if (!job) {
      job = countFromOpenStreetMap(lat, lng, 15_000);
      inflight.set(key, job);
      job.finally(() => inflight.delete(key)).catch(() => {});
    }
    const counts = await job;
    const index = await prisma.cityIndex.upsert({
      where: { key },
      create: { key, name, ...counts },
      update: { name, ...counts },
    });
    res.json({ index });
  } catch {
    if (cached) return res.json({ index: cached, stale: true });
    res.status(503).json({ error: "Couldn't count this city's spots right now." });
  }
});
