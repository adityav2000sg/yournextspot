import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth } from "../lib/auth.js";
import { rankPhotos, type GPhoto } from "../lib/photoPick.js";

/**
 * A real photo of a venue from Google Places (New), for the app's big hero spots.
 * Cost control:
 * - Finding the place (Text Search, IDs only) and listing its photos (Place Details, IDs only) are free.
 * - Only the photo itself is billed (Place Photos: 1,000 free a month, then $7 per 1,000).
 * - Google place IDs are cached for good, so each place is looked up once for everyone.
 * - A hard daily cap (GOOGLE_PHOTOS_DAILY_CAP, default 60 ≈ 1,800 a month, at most about $5.60) stops runaway bills.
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
  rank: z.coerce.number().int().min(0).max(1).default(0),
});


const BASE = "https://places.googleapis.com/v1";

async function googleId(key: string, name: string, lat: number, lng: number): Promise<string | null> {
  const known = await prisma.googlePlaceRef.findUnique({ where: { key } });
  if (known) return known.googleId;
  const r = await fetch(`${BASE}/places:searchText`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": "places.id" },
    body: JSON.stringify({ textQuery: name, pageSize: 1, locationBias: { circle: { center: { latitude: lat, longitude: lng }, radius: 250 } } }),
  });
  if (!r.ok) return null;   // don't cache failures: try again next time
  const data = (await r.json()) as { places?: { id: string }[] };
  const id = data.places?.[0]?.id ?? null;
  await prisma.googlePlaceRef.upsert({ where: { key }, create: { key, googleId: id }, update: { googleId: id, checkedAt: new Date() } });
  return id;
}

/** Takes one unit of today's allowance, or returns false when it's used up. */
async function spend(): Promise<boolean> {
  const day = new Date().toISOString().slice(0, 10);
  const row = await prisma.googlePhotoUsage.upsert({ where: { day }, create: { day, count: 1 }, update: { count: { increment: 1 } } });
  return row.count <= env.googlePhotosDailyCap;
}

placePhotosRouter.get("/place-photo", requireAuth, async (req: Request, res) => {
  if (!env.googlePlacesKey) return res.status(503).json({ error: "Venue photos aren't switched on yet.", code: "photos_off" });
  const q = query.safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "Check the place details." });
  const { key, name, lat, lng, w } = q.data;

  const id = await googleId(key, name, lat, lng);
  if (!id) return res.status(404).json({ error: "No photo for this place." });

  // Photo names can't be stored, so list them fresh (free: Place Details, IDs only).
  const d = await fetch(`${BASE}/places/${encodeURIComponent(id)}`, {
    headers: { "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": "photos" },
  });
  if (!d.ok) return res.status(502).json({ error: "Couldn't reach Google." });
  const details = (await d.json()) as { photos?: GPhoto[] };
  const photo = rankPhotos(details.photos ?? [])[q.data.rank];
  if (!photo) return res.status(404).json({ error: "No photo for this place." });

  if (!(await spend())) return res.status(429).json({ error: "Today's photo allowance is used up.", code: "cap" });

  const m = await fetch(`${BASE}/${photo.name}/media?maxWidthPx=${w}&skipHttpRedirect=true`, {
    headers: { "X-Goog-Api-Key": env.googlePlacesKey },
  });
  if (!m.ok) return res.status(502).json({ error: "Couldn't reach Google." });
  const media = (await m.json()) as { photoUri?: string };
  if (!media.photoUri) return res.status(404).json({ error: "No photo for this place." });
  const author = photo.authorAttributions?.[0];
  res.json({ url: media.photoUri, attribution: author?.displayName ?? null, attributionUrl: author?.uri ?? null });
});
