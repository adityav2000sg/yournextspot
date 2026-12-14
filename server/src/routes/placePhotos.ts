import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { rankPhotos, type GPhoto } from "../lib/photoPick.js";
import { slidingWindow } from "../lib/rateLimit.js";

/**
 * A real photo of a venue from Google Places (New), for the app's big hero spots.
 * Cost control:
 * - Finding the place (Text Search, IDs only) and listing its photos (Place Details, IDs only) are free.
 * - Only the photo itself is billed (Place Photos: 1,000 free a month, then $7 per 1,000).
 * - Google place IDs are cached for good, so each place is looked up once for everyone.
 * - A hard daily cap of 32 (at most 992 a month, inside the free 1,000) keeps it free; GOOGLE_PHOTOS_DAILY_CAP can only lower it.
 * Mounted under /native.
 */
export const placePhotosRouter = Router();

const query = z.object({
  key: z.string().min(1).max(200),
  name: z.string().min(1).max(200),
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  w: z.coerce.number().int().min(200).max(1600).default(900),
  // 0 = our best pick; 1 = the runner-up (the app asks once more when the first one turns out to be a logo).
  // Leave out to get the saved cover; the app passes it only to fetch a specific candidate.
  rank: z.coerce.number().int().min(0).max(7).optional(),
});


const BASE = "https://places.googleapis.com/v1";
// Google answers in well under a second; a hung connection mustn't hold the request (or the phone) for minutes.
const TIMEOUT_MS = 5000;

/** Google's place ID for one of ours; null when Google has no match, "error" when Google couldn't be reached. */
async function googleId(key: string, name: string, lat: number, lng: number): Promise<string | null | "error"> {
  const known = await prisma.googlePlaceRef.findUnique({ where: { key } });
  if (known) return known.googleId;
  let id: string | null;
  try {
    const r = await fetch(`${BASE}/places:searchText`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": "places.id" },
      body: JSON.stringify({ textQuery: name, pageSize: 1, locationBias: { circle: { center: { latitude: lat, longitude: lng }, radius: 250 } } }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!r.ok) return null;   // don't cache failures: try again next time
    const data = (await r.json()) as { places?: { id: string }[] };
    id = data.places?.[0]?.id ?? null;
  } catch (e) {
    console.warn("Google place lookup failed:", e instanceof Error ? e.message : e);
    return "error";
  }
  await prisma.googlePlaceRef.upsert({ where: { key }, create: { key, googleId: id }, update: { googleId: id, checkedAt: new Date() } });
  return id;
}

/** Takes one unit of today's allowance, or returns false when it's used up. */
async function spend(): Promise<boolean> {
  const day = new Date().toISOString().slice(0, 10);
  const row = await prisma.googlePhotoUsage.upsert({ where: { day }, create: { day, count: 1 }, update: { count: { increment: 1 } } });
  return row.count <= env.googlePhotosDailyCap;
}

const me = (req: Request) => (req as Request & { auth?: AuthPayload }).auth;
const personPhotos = slidingWindow(20, 24 * 3_600_000, "placePhotos.personPhotos");
const isAdmin = (req: Request) => env.adminEmails.includes((me(req)?.email ?? "").toLowerCase());

/** Google's photos for a place, best first (listing them is free: Place Details, IDs only). */
async function photosFor(key: string, name: string, lat: number, lng: number): Promise<GPhoto[] | "error"> {
  const id = await googleId(key, name, lat, lng);
  if (id === "error") return "error";
  if (!id) return [];
  // Photo names can't be stored, so list them fresh each time.
  try {
    const d = await fetch(`${BASE}/places/${encodeURIComponent(id)}`, {
      headers: { "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": "photos" },
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!d.ok) return "error";
    const details = (await d.json()) as { photos?: GPhoto[] };
    return rankPhotos(details.photos ?? []);
  } catch (e) {
    console.warn("Google place photos failed:", e instanceof Error ? e.message : e);
    return "error";
  }
}

/** One billed download. Null when Google gave nothing back. */
async function media(photo: GPhoto, w: number) {
  let photoUri: string | undefined;
  try {
    const m = await fetch(`${BASE}/${photo.name}/media?maxWidthPx=${w}&skipHttpRedirect=true`, {
      headers: { "X-Goog-Api-Key": env.googlePlacesKey },
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!m.ok) return null;
    ({ photoUri } = (await m.json()) as { photoUri?: string });
  } catch (e) {
    console.warn("Google photo download failed:", e instanceof Error ? e.message : e);
    return null;
  }
  if (!photoUri) return null;
  const author = photo.authorAttributions?.[0];
  return { url: photoUri, attribution: author?.displayName ?? null, attributionUrl: author?.uri ?? null };
}

/**
 * The cover for a place. We remember which of Google's photos won (our own pick, not Google's data), so after
 * one person's phone has rejected a logo, everyone else downloads only the winner: one paid photo, not two.
 */
placePhotosRouter.get("/place-photo", requireAuth, async (req: Request, res) => {
  if (!env.googlePlacesKey) return res.status(503).json({ error: "Venue photos aren't switched on yet.", code: "photos_off" });
  const q = query.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Check the place details." });
  const { key, name, lat, lng, w } = q.data;

  const photos = await photosFor(key, name, lat, lng);
  if (photos === "error") return res.status(502).json({ error: "Couldn't reach Google." });
  const saved = await prisma.googlePlaceRef.findUnique({ where: { key } });
  const rank = q.data.rank ?? saved?.coverRank ?? 0;
  const photo = photos[rank];
  if (!photo) return res.status(404).json({ error: "No photo for this place." });

  // The daily allowance is shared, so one phone gets a fair slice of it, not all of it.
  if (!personPhotos.take(me(req)!.userId)) return res.status(429).json({ error: "Today's photo allowance is used up.", code: "cap" });
  if (!(await spend())) return res.status(429).json({ error: "Today's photo allowance is used up.", code: "cap" });
  const out = await media(photo, w);
  if (!out) return res.status(502).json({ error: "Couldn't reach Google." });
  res.json({ ...out, rank });
});

/** Free (our own database only): has an editor locked a cover here? Then the app skips the website photo. */
placePhotosRouter.get("/place-photo/status", requireAuth, async (req: Request, res) => {
  const key = z.string().min(1).max(200).safeParse(req.query.key);
  if (!key.success) return res.status(400).json({ error: "Check the place details." });
  const saved = await prisma.googlePlaceRef.findUnique({ where: { key: key.data } });
  res.json({ locked: saved?.coverLocked ?? false });
});

const pick = z.object({ key: z.string().min(1).max(200), rank: z.number().int().min(0).max(7), reason: z.enum(["skip", "pick"]) });

/**
 * Save a cover choice for everyone. "skip": a phone found this one was a logo or a menu, so move on to the next
 * (never past a cover someone chose by hand). "pick": an editor (ADMIN_EMAILS) chose it in Change cover, which locks it for everyone.
 */
placePhotosRouter.post("/place-photo/cover", requireAuth, async (req: Request, res) => {
  const b = pick.safeParse(req.body);
  if (!b.success) return res.status(400).json({ error: "Check the place details." });
  const { key, rank, reason } = b.data;
  const saved = await prisma.googlePlaceRef.findUnique({ where: { key } });
  if (!saved) return res.status(404).json({ error: "No photo for this place." });
  if (reason === "skip") {
    if (saved.coverLocked || (saved.coverRank ?? 0) !== rank) return res.json({ rank: saved.coverRank ?? 0 });
    const next = Math.min(rank + 1, 7);
    await prisma.googlePlaceRef.update({ where: { key }, data: { coverRank: next } });
    return res.json({ rank: next });
  }
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can change a cover." });
  await prisma.googlePlaceRef.update({ where: { key }, data: { coverRank: rank, coverLocked: true } });
  res.json({ rank, locked: true });
});

/**
 * Up to four candidates for Change cover (editors only). Each one is a paid download, so they come out of the same daily cap,
 * and we stop early if the cap runs out.
 */
placePhotosRouter.get("/place-photo/candidates", requireAuth, async (req: Request, res) => {
  if (!isAdmin(req)) return res.status(403).json({ error: "Only Chili's editors can change a cover." });
  if (!env.googlePlacesKey) return res.status(503).json({ error: "Venue photos aren't switched on yet.", code: "photos_off" });
  const q = query.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Check the place details." });
  const { key, name, lat, lng } = q.data;
  const photos = await photosFor(key, name, lat, lng);
  if (photos === "error") return res.status(502).json({ error: "Couldn't reach Google." });
  const saved = await prisma.googlePlaceRef.findUnique({ where: { key } });
  const out: { rank: number; url: string; attribution: string | null }[] = [];
  for (const [rank, photo] of photos.slice(0, 4).entries()) {
    if (!(await spend())) break;
    const m = await media(photo, 1600);   // same price at any size
    if (m) out.push({ rank, url: m.url, attribution: m.attribution });
  }
  if (!out.length && photos.length) return res.status(429).json({ error: "Today's photo allowance is used up.", code: "cap" });
  res.json({ candidates: out, current: saved?.coverRank ?? 0, locked: saved?.coverLocked ?? false, admin: isAdmin(req) });
});
