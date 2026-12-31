import { Router, type Request, type Response } from "express";
import {
  MAX_PLAYERS, ShowdownError, createRoom, getRoom, joinRoom, setCity, setHere, leaveRoom, offerCards, openMine, personalCode, playAgain, publicRoom,
  secretToId, startRoom, submitSwipes, touch, vote, waitForChange,
} from "../lib/showdown.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { liveAuth, requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { prisma } from "../prisma.js";
import { hasPush, pushToUser } from "../lib/push.js";
import { firstOf, pushText, type Lang } from "../lib/pushText.js";
import { pickInvitees } from "../lib/showdownInvite.js";

/**
 * Chili Showdown rooms. Joining needs no sign-in: a room code plus a per-player secret is enough
 * for a game that lasts two minutes. Phones long-poll GET /:code?v=<version> for changes.
 * POST /mine (signed in) opens the lobby on the person's own code, the one they give friends.
 */
export const showdownRouter = Router();

// A light per-IP limit on room creation so nobody can fill memory.
const created = new Map<string, number[]>();
function limitCreate(ip: string) {
  const now = Date.now();
  const recent = (created.get(ip) ?? []).filter((t) => now - t < 10 * 60_000);
  if (recent.length >= 30) throw new ShowdownError(429, "You've tried too many times. Please wait a few minutes.");
  recent.push(now);
  created.set(ip, recent);
}
setInterval(() => created.clear(), 60 * 60_000).unref();

// Wrong codes per IP: 30 a minute is plenty for typos, far too few to sweep the code space.
const misses = slidingWindow(30, 60_000, "showdown.misses");
const ipOf = (req: Request) => req.ip || "unknown";
const tooManyMisses = (req: Request, res: Response) => {
  if (misses.allowed(ipOf(req))) return false;
  res.status(429).json({ error: "Too many tries. Try again in a minute." });
  return true;
};
const countMiss = (req: Request, e: unknown) => {
  if (e instanceof ShowdownError && e.status === 404) misses.hit(ipOf(req));
};

function send(res: Response, fn: () => unknown) {
  try {
    res.set("Cache-Control", "no-store").json(fn());
  } catch (e) {
    if (e instanceof ShowdownError) return res.status(e.status).json({ error: e.message });
    console.error("showdown", e);
    res.status(500).json({ error: "Something went wrong. Try again." });
  }
}

const secretOf = (req: Request): unknown => req.header("x-showdown-secret") ?? req.body?.secret;

showdownRouter.post("/", (req, res) =>
  send(res, () => {
    limitCreate(req.ip || "unknown");
    const { room, me } = createRoom(req.body?.name, req.body?.vibe);
    setHere(room, me.id, req.body?.here);
    return { room: publicRoom(room, me.id), me: { id: me.id, secret: me.secret } };
  })
);

// My code: the same code every time, so it can be given out once and used whenever.
showdownRouter.post("/mine", requireAuth, (req, res) =>
  send(res, () => {
    const userId = (req as Request & { auth: AuthPayload }).auth.userId;
    limitCreate(`user:${userId}`);
    const { room, me } = openMine(userId, req.body?.name, req.body?.vibe, secretOf(req));
    setHere(room, me.id, req.body?.here);
    return { room: publicRoom(room, me.id), me: { id: me.id, secret: me.secret }, myCode: personalCode(userId) };
  })
);

showdownRouter.post("/:code/join", async (req, res) => {
  if (tooManyMisses(req, res)) return;
  const userId = (await liveAuth(req))?.userId;
  // Someone blocked either way can't walk into the other's own lobby: it looks like any wrong code.
  const owner = (() => { try { return getRoom(req.params.code).ownerId; } catch { return undefined; } })();
  const shut = owner && userId && owner !== userId && (await blockedIds(owner)).has(userId);
  send(res, () => {
    try {
      if (shut) getRoom("");   // throws the usual "no game on that code" 404
      const { room, me } = joinRoom(req.params.code, req.body?.name, userId);
      setHere(room, me.id, req.body?.here);
      return { room: publicRoom(room, me.id), me: { id: me.id, secret: me.secret } };
    } catch (e) {
      countMiss(req, e);
      throw e;
    }
  });
});

showdownRouter.get("/:code", async (req, res) => {
  if (tooManyMisses(req, res)) return;
  try {
    const room = getRoom(req.params.code);
    touch(room, secretOf(req));
    const since = Number(req.query.v);
    if (Number.isFinite(since)) {
      let closed = false;
      req.on("close", () => (closed = true));
      await waitForChange(room, since, 25_000);
      if (closed) return;
    }
    const r = getRoom(req.params.code);
    res.set("Cache-Control", "no-store").json({ room: publicRoom(r, secretToId(r, secretOf(req))) });
  } catch (e) {
    countMiss(req, e);
    if (e instanceof ShowdownError) return res.status(e.status).json({ error: e.message });
    res.status(500).json({ error: "Something went wrong. Try again." });
  }
});

const act = (fn: (code: string, secret: unknown, body: Record<string, unknown>) => void) =>
  (req: Request, res: Response) =>
    send(res, () => {
      const secret = secretOf(req);
      fn(req.params.code, secret, req.body ?? {});
      const r = getRoom(req.params.code);
      return { room: publicRoom(r, secretToId(r, secret)) };
    });

showdownRouter.post("/:code/cards", act((code, s, b) =>
  offerCards(code, s, b.cards as never[], b.nearby as never[] | undefined, b.vibe as string | undefined)));
showdownRouter.post("/:code/start", act((code, s) => startRoom(code, s)));
// Where this phone is now (city level): { here: { name, country, lat, lng } }.
showdownRouter.post("/:code/here", act((code, s, b) => { const r = getRoom(code); const id = secretToId(r, s); if (id) setHere(r, id, b.here); }));
// Host only: the city this Showdown is for, even if people are elsewhere: { city: { name, country, lat, lng } }.
showdownRouter.post("/:code/city", act((code, s, b) => setCity(code, s, b.city)));
showdownRouter.post("/:code/swipes", act((code, s, b) => submitSwipes(code, s, b.likes)));
showdownRouter.post("/:code/vote", act((code, s, b) => vote(code, s, Number(b.match), b.pick)));
showdownRouter.post("/:code/again", act((code, s) => playAgain(code, s)));
// Invite friends into a game in its lobby: each gets a push that opens the game. Friends only, at most
// 10 invite rounds per person in 10 minutes, and a repeat invite to the same game replaces the last one.
const invites = slidingWindow(10, 10 * 60_000, "showdown.invites");
showdownRouter.post("/:code/invite", requireAuth, async (req, res) => {
  const userId = (req as Request & { auth: AuthPayload }).auth.userId;
  if (!invites.take(`user:${userId}`)) return res.status(429).json({ error: "That's a lot of invites. Try again in a few minutes." });
  try {
    const room = getRoom(req.params.code);
    const meId = secretToId(room, secretOf(req));
    if (!meId) return res.status(403).json({ error: "Join the game first." });
    if (room.phase !== "lobby") return res.status(409).json({ error: "The game's already started." });
    const requested: unknown[] = Array.isArray(req.body?.friendIds) ? req.body.friendIds.slice(0, 50) : [];
    const asked = requested.filter((x): x is string => typeof x === "string");
    const [rows, blocked, inviter] = await Promise.all([
      prisma.friendship.findMany({
        where: { status: "accepted", OR: [{ requesterId: userId, addresseeId: { in: asked } }, { addresseeId: userId, requesterId: { in: asked } }] },
        select: { requesterId: true, addresseeId: true },
      }),
      blockedIds(userId),
      prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } }),
    ]);
    const friends = new Set(rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)));
    const inRoom = new Set(room.players.map((p) => p.userId).filter((x): x is string => !!x));
    const ids = pickInvitees(asked, { inviterId: userId, friends, blocked, inRoom, seats: MAX_PLAYERS - room.players.length });
    const inviterName = inviter?.displayName ?? room.players.find((p) => p.id === meId)?.name;
    const alert = (l: Lang) => pushText.showdownInvite(firstOf(inviterName, l, l === "en" ? "Someone" : undefined), l);
    const code = room.code;
    const sent = await Promise.all(ids.map((id) =>
      pushToUser(id, alert, { thread: "showdown", kind: "showdown", collapseId: `showdown-${code}-${userId}`, data: { code, url: `yournextspot://showdown/${code}` }, from: userId })));
    res.set("Cache-Control", "no-store").json({ invited: ids.length, delivered: sent.filter(Boolean).length, push: hasPush });
  } catch (e) {
    countMiss(req, e);
    if (e instanceof ShowdownError) return res.status(e.status).json({ error: e.message });
    console.error("showdown invite", e);
    res.status(500).json({ error: "Something went wrong. Try again." });
  }
});

showdownRouter.post("/:code/leave", (req, res) =>
  send(res, () => {
    leaveRoom(req.params.code, secretOf(req));
    return { ok: true };
  })
);
