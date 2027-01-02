import { NOT_REPORTED } from "../lib/moderation.js";
import { Router, type Request } from "express";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { acceptFollower, asAccount, closeness, endFollow, follow, followerIds, followingIds, relation, relations, requestIds, sharesTable } from "../lib/follows.js";
import { hasR2 } from "../env.js";
import { sendClean } from "../lib/cleanMedia.js";
import { unmask } from "../lib/mask.js";
import { readRange } from "../lib/r2.js";
import { distinctPlaces } from "../lib/friendStats.js";
import { pushFollowEvent, pushFriendEvent } from "../lib/push.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { blockedIds, mutedIds } from "../lib/social.js";
import { passportFor, person, requestOrAccept, takeFor } from "./native.js";
import { langFrom } from "../lib/pushText.js";

/**
 * Following, the Instagram way (lib/follows.ts), mounted under /native. New paths only: apps from before it keep
 * using /friends, which these leave as it was.
 */
export const followsRouter = Router();
const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth.userId;
const GONE = { error: "That person isn't on Chili any more." };
const PAGE = 50;

const followTries = slidingWindow(200, 24 * 3_600_000, "follows.followTries");
const lookTries = slidingWindow(600, 3_600_000, "follows.lookTries");   // opening profiles: plenty for a person, slow for a scraper

for (const p of ["visitId", "mediaId"]) followsRouter.param(p, (req, _res, next, v: string) => { req.params[p] = unmask(v); next(); });

/** Someone `viewer` may know exists: not gone, banned or blocked either way. */
async function someone(viewer: string, id: string) {
  if (viewer === id || (await blockedIds(viewer)).has(id)) return null;
  const u = await prisma.user.findUnique({ where: { id } });
  return u && !u.bannedAt ? u : null;
}

/** Follow: "following" (public), "requested" (private), or "friends" when they already follow you. */
followsRouter.post("/follow/:id", requireAuth, async (req, res) => {
  const viewer = me(req), other = String(req.params.id);
  if (viewer === other) return res.status(400).json({ error: "That's you." });
  if (!followTries.take(viewer)) return res.status(429).json(TOO_MANY);
  const target = await someone(viewer, other);
  if (!target) return res.status(404).json(GONE);
  if (!target.account) {
    // They haven't chosen yet, so it's a friend request, and their yes lets each see the other. The app says so.
    const status = await requestOrAccept(viewer, other);
    return res.json({ status, friendsWhenAccepted: status === "requested" });
  }
  const { status, news } = await follow(viewer, other);
  if (news) void pushFollowEvent(other, viewer, status === "requested" ? "followRequest" : "followed");
  res.json({ status });
});

/** Unfollow, or take a request back. They aren't told. */
followsRouter.delete("/follow/:id", requireAuth, async (req, res) => {
  await endFollow(me(req), String(req.params.id));
  res.status(204).end();
});

/** Say yes to a request. */
followsRouter.post("/followers/:id/accept", requireAuth, async (req, res) => {
  const viewer = me(req), other = String(req.params.id);
  if (!(await someone(viewer, other))) return res.status(404).json(GONE);
  const wasFriendRequest = await prisma.friendship.findFirst({ where: { requesterId: other, addresseeId: viewer, status: "pending" }, select: { id: true } });
  const status = await acceptFollower(viewer, other);
  if (!status) return res.status(404).json({ error: "That request is no longer open." });
  if (wasFriendRequest) void pushFriendEvent(other, viewer, "yes");
  else void pushFollowEvent(other, viewer, "followYes");
  res.json({ status });
});

/** Remove a follower, or say no to a request. They aren't told, and you go on following them. */
followsRouter.delete("/followers/:id", requireAuth, async (req, res) => {
  await endFollow(String(req.params.id), me(req));
  res.status(204).end();
});

/** Everyone waiting for your yes. */
followsRouter.get("/follow-requests", requireAuth, async (req, res) => {
  const viewer = me(req), waiting = await requestIds(viewer);
  res.set("Cache-Control", "private, no-store").json({ people: await cards(viewer, waiting.map((w) => w.id)) });
});

/** People as rows, in the order given, each with where you stand. Blocked and banned people are left out. */
async function cards(viewer: string, ids: string[]) {
  const blocked = await blockedIds(viewer);
  const [users, rel] = await Promise.all([
    prisma.user.findMany({ where: { id: { in: ids.filter((id) => !blocked.has(id)) }, bannedAt: null }, select: { id: true, displayName: true, avatarAt: true, username: true, account: true } }),
    relations(viewer, ids),
  ]);
  const byId = new Map(users.map((u) => [u.id, u]));
  return ids.flatMap((id) => {
    const u = byId.get(id);
    return u ? [{ ...person(u), account: asAccount(u.account), ...(id === viewer ? { you: true } : { relation: rel.get(id) }) }] : [];
  });
}

/** Someone's followers or following: yours always, theirs when you can see their visits. ?from= for the next page. */
for (const side of ["followers", "following"] as const) {
  followsRouter.get(`/people/:id/${side}`, requireAuth, async (req, res) => {
    const viewer = me(req), id = req.params.id === "me" ? viewer : String(req.params.id);
    if (id !== viewer) {
      if (!lookTries.take(viewer)) return res.status(429).json(TOO_MANY);
      const owner = await someone(viewer, id);
      if (!owner) return res.status(404).json(GONE);
      if (!owner.account || !owner.publicProfile || (await closeness(viewer, id)) === "none") return res.json({ hidden: true, people: [], next: null });
    }
    const all = await (side === "followers" ? followerIds(id) : followingIds(id));
    const from = Math.max(0, Math.trunc(Number(req.query.from)) || 0), next = from + PAGE;
    res.set("Cache-Control", "private, no-store").json({ hidden: false, people: await cards(viewer, all.slice(from, next)), next: next < all.length ? next : null });
  });
}

/**
 * Anyone's page. `sees` is what you are to them: friend, follower, anyone (public), or none, when it's their name,
 * photo and numbers alone. Someone who hasn't chosen an account shows only a name and photo to people who aren't friends.
 */
followsRouter.get("/people/:id", requireAuth, async (req, res) => {
  const viewer = me(req), id = String(req.params.id);
  if (!lookTries.take(viewer)) return res.status(429).json(TOO_MANY);
  const owner = await someone(viewer, id);
  if (!owner) return res.status(404).json(GONE);
  const [near, rel, muted] = await Promise.all([closeness(viewer, id), relation(viewer, id), mutedIds(viewer)]);
  const head = { person: person(owner), account: asAccount(owner.account), sees: near, relation: rel, muted: muted.has(id) };
  res.set("Cache-Control", "private, no-store");
  if (!owner.account && near === "none") return res.json({ ...head, sharing: false });

  const [followers, following, blocked] = await Promise.all([followerIds(id), followingIds(id), blockedIds(viewer)]);
  const mine = new Set(await followingIds(viewer));
  // "Followed by Priya and Arjun": people you follow who follow them.
  const known = followers.filter((f) => mine.has(f) && !blocked.has(f));
  const numbers = {
    followerCount: followers.length, followingCount: following.length,
    followedBy: owner.publicProfile ? { count: known.length, people: (await cards(viewer, known.slice(0, 2))).map(({ id, name, avatarVersion }) => ({ id, name, avatarVersion })) } : null,
  };
  if (near === "none" || !owner.shareVisits) {
    const places = owner.shareVisits ? await prisma.visitEntry.findMany({
      where: { userId: id, verdict: { not: null }, justMe: false, ...NOT_REPORTED }, select: { applePlaceId: true, customName: true, city: true, customArea: true },
    }) : null;
    const spots = places && distinctPlaces(places);
    return res.json({ ...head, ...numbers, sharing: false, spots });
  }
  const passport = await passportFor(viewer, owner, near, req.query.tz, langFrom(req.get("accept-language")));
  res.json({ ...head, ...numbers, sharing: true, spots: passport.stats.spots, ...passport });
});

/** One of their visits, with what someone like you may see of it. */
followsRouter.get("/people/:id/visits/:visitId", requireAuth, async (req, res) => {
  const viewer = me(req), id = String(req.params.id);
  if (!lookTries.take(viewer)) return res.status(429).json(TOO_MANY);
  const owner = await someone(viewer, id);
  const near = owner ? await closeness(viewer, id) : "none";
  const visit = owner?.shareVisits && near !== "none"
    ? await prisma.visitEntry.findFirst({ where: { id: String(req.params.visitId), userId: id, verdict: { not: null }, justMe: false, ...NOT_REPORTED } }) : null;
  if (!owner || !visit) return res.status(404).json({ error: "That visit isn't there any more." });
  res.set("Cache-Control", "private, no-store").json({ person: person(owner), sees: near, visit: await takeFor(viewer, owner, visit, near) });
});

const mediaTries = slidingWindow(3000, 3_600_000, "follows.mediaTries");   // a player asks for one video in many parts

/** A photo or video on that visit, for someone who may see it, with where and when it was taken removed (lib/cleanMedia.ts). */
followsRouter.get("/people/:id/visits/:visitId/media/:mediaId", requireAuth, async (req, res) => {
  const viewer = me(req), id = String(req.params.id), gone = { error: "That photo isn't there any more." };
  if (!mediaTries.take(viewer)) return res.status(429).json(TOO_MANY);
  const owner = await someone(viewer, id);
  const may = owner && hasR2 && (owner.shareVisits && owner.sharePhotos && (await closeness(viewer, id)) !== "none" || await sharesTable(viewer, id, String(req.params.visitId)));
  if (!may) return res.status(404).json(gone);
  const visit = await prisma.visitEntry.findFirst({ where: { id: String(req.params.visitId), userId: id, verdict: { not: null }, justMe: false, ...NOT_REPORTED }, select: { clientKey: true } });
  const photo = visit?.clientKey ? await prisma.cloudPhoto.findFirst({ where: { id: String(req.params.mediaId), userId: id, visitClientKey: visit.clientKey, uploaded: true } }) : null;
  if (!photo) return res.status(404).json(gone);
  try { await sendClean(req, res, photo, readRange); } catch (e) {
    console.warn("Media not sent:", (e as Error).message);
    if (res.headersSent) res.destroy(); else res.status(502).json({ error: "Couldn't load that. Try again." });
  }
});
