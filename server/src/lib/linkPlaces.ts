import { prisma } from "../prisma.js";
import { isPrivateHost } from "./linkReader.js";

/**
 * Which place a Reel, a TikTok or a page is about, as the people who shared it to Chili said. Instagram hands an app the
 * link and nothing else, so the first person types the name and the next one has it filled in.
 *
 * One answer per person and post; most people wins, then the newest. Who said it is never sent out. The phone looks the
 * place up on Apple Maps by its id before it shows anything, so words somebody made up never reach another person.
 */

/** The same post, however it was shared: no tracking, no "www". Null when it isn't a public page. */
export function postKey(raw: string): string | null {
  let u: URL;
  try { u = new URL(raw.trim()); } catch { return null; }
  if (u.protocol !== "https:" && u.protocol !== "http:") return null;
  const host = u.hostname.toLowerCase().replace(/^(www|m)\./, "");
  if (isPrivateHost(host) || u.username || u.password) return null;
  const path = u.pathname.replace(/\/+$/, "");
  if (host === "instagram.com" || host === "instagr.am") {
    // instagram.com/reel/CODE, /reels/CODE, /p/CODE and /name/reel/CODE are one post. A profile or a story isn't one.
    const code = path.match(/\/(?:reels?|p|tv)\/([A-Za-z0-9_-]{5,40})$/)?.[1];
    return code ? `instagram:${code}` : null;
  }
  if (host === "tiktok.com" || host.endsWith(".tiktok.com")) {
    const id = path.match(/\/(?:video|photo)\/(\d{8,25})$/)?.[1];
    // A short link (vm.tiktok.com/abc) is its own: we'd have to open it to know the video.
    return id ? `tiktok:${id}` : path.length > 1 ? `${host}${path}`.slice(0, 300) : null;
  }
  // Any other site: an article can be about one place, a front page isn't, and a map link already says which.
  if (path.length < 2 || /(^|\.)(google\.[a-z.]+|goo\.gl|apple\.com)$/.test(host)) return null;
  return `${host}${path}`.slice(0, 300);
}

type Said = { key?: unknown; name?: unknown; lat?: unknown; lng?: unknown };

export async function rememberPlace(userId: string, link: string, place: Said): Promise<boolean> {
  const key = postKey(link);
  const { name, lat, lng } = place, placeKey = place.key;
  if (!key || typeof placeKey !== "string" || typeof name !== "string" || typeof lat !== "number" || typeof lng !== "number") return false;
  // Apple's own id only: a place somebody put on the map themselves can't be looked up by another phone.
  if (!/^[A-Z0-9]{8,40}$/.test(placeKey) || !name.trim() || Math.abs(lat) > 90 || Math.abs(lng) > 180 || (!lat && !lng)) return false;
  const data = { placeKey, name: name.trim().slice(0, 200), lat, lng, at: new Date() };
  await prisma.linkPlace.upsert({ where: { link_userId: { link: key, userId } }, create: { link: key, userId, ...data }, update: data });
  return true;
}

/** What most people said, or null. Your own answer wins for you. */
export async function placeOf(userId: string, link: string): Promise<{ key: string; name: string; lat: number; lng: number } | null> {
  const key = postKey(link);
  if (!key) return null;
  const rows = await prisma.linkPlace.findMany({ where: { link: key, user: { bannedAt: null } }, orderBy: { at: "desc" }, take: 200 });
  const count = new Map<string, number>();
  for (const r of rows) count.set(r.placeKey, (count.get(r.placeKey) ?? 0) + 1);
  const best = rows.find((r) => r.userId === userId) ?? rows.reduce<(typeof rows)[number] | null>((b, r) => (!b || count.get(r.placeKey)! > count.get(b.placeKey)! ? r : b), null);
  return best && { key: best.placeKey, name: best.name, lat: best.lat, lng: best.lng };
}
