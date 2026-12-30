import { waitingFor } from "./chats.js";
import { slidingWindow } from "./rateLimit.js";
import http2 from "node:http2";
import crypto from "node:crypto";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { alertPhoto } from "./alertPhoto.js";
import { unsurePlace } from "./waitingNames.js";

/**
 * Instant friend alerts through Apple's push service (APNs), so "Maya wants to be friends on Chili" arrives the
 * moment she asks, not whenever iOS next wakes the app for its background check.
 *
 * Needs APNS_KEY_ID and APNS_KEY (the .p8 text) in the environment. Without them nothing is sent and every call
 * here is a no-op, so phones keep their own background check. Sending never fails or slows the request that
 * caused it: callers fire and forget.
 */

/** The .p8 as PEM, whether Railway kept its line breaks, got them as "\n", or had them flattened to spaces. */
export function pemFrom(raw: string): string {
  const text = raw.replace(/\\n/g, "\n").trim();
  const body = text.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "").replace(/\s+/g, "");
  if (!body) return "";
  return `-----BEGIN PRIVATE KEY-----\n${body.match(/.{1,64}/g)!.join("\n")}\n-----END PRIVATE KEY-----\n`;
}

let key: crypto.KeyObject | null = null;
try {
  const pem = pemFrom(env.apnsKey);
  if (pem && env.apnsKeyId) key = crypto.createPrivateKey(pem);
} catch (e) {
  console.warn("APNS_KEY isn't a readable .p8 key, so friend alerts won't be pushed:", (e as Error).message);
}

export const hasPush = key !== null;

const b64url = (b: Buffer | string) => Buffer.from(b).toString("base64url");

let cached: { jwt: string; at: number } | null = null;
/** Apple wants a fresh signed token at most every hour and no more than every 20 minutes: we renew at 50. */
export function providerToken(k: crypto.KeyObject, keyId: string, teamId: string, now = Math.floor(Date.now() / 1000)): string {
  const head = b64url(JSON.stringify({ alg: "ES256", kid: keyId }));
  const claims = b64url(JSON.stringify({ iss: teamId, iat: now }));
  const sig = crypto.sign("sha256", Buffer.from(`${head}.${claims}`), { key: k, dsaEncoding: "ieee-p1363" });
  return `${head}.${claims}.${b64url(sig)}`;
}
function bearer(): string {
  const now = Math.floor(Date.now() / 1000);
  if (!cached || now - cached.at > 50 * 60) cached = { jwt: providerToken(key!, env.apnsKeyId, env.appleTeamId, now), at: now };
  return cached.jwt;
}

export const hosts = { production: "https://api.push.apple.com", sandbox: "https://api.sandbox.push.apple.com" };
const sessions = new Map<string, http2.ClientHttp2Session>();
/** One long-lived HTTP/2 connection per Apple host, as Apple asks; reopened if it drops. */
function session(host: string): http2.ClientHttp2Session {
  const open = sessions.get(host);
  if (open && !open.closed && !open.destroyed) return open;
  const s = http2.connect(host);
  s.on("error", () => sessions.delete(host));
  s.on("close", () => sessions.delete(host));
  s.on("goaway", () => sessions.delete(host));
  s.unref();
  sessions.set(host, s);
  return s;
}

type Sent = { status: number; reason?: string };
export function send(token: string, sandbox: boolean, payload: object, collapseId: string): Promise<Sent> {
  return new Promise((resolve) => {
    let req: http2.ClientHttp2Stream;
    try {
      req = session(sandbox ? hosts.sandbox : hosts.production).request({
        ":method": "POST",
        ":path": `/3/device/${token}`,
        authorization: `bearer ${bearer()}`,
        "apns-topic": env.apnsTopic,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-expiration": String(Math.floor(Date.now() / 1000) + 24 * 3600),
        "apns-collapse-id": collapseId.slice(0, 64),
        "content-type": "application/json",
      });
    } catch {
      return resolve({ status: 0 });
    }
    let status = 0;
    let body = "";
    req.setEncoding("utf8");
    req.setTimeout(10_000, () => req.close(http2.constants.NGHTTP2_CANCEL));
    req.on("response", (h) => { status = Number(h[":status"] ?? 0); });
    req.on("data", (c: string) => { body += c; });
    req.on("close", () => {
      let reason: string | undefined;
      try { reason = body ? JSON.parse(body).reason : undefined; } catch { /* not JSON */ }
      resolve({ status, reason });
    });
    req.on("error", () => resolve({ status: 0 }));
    req.end(JSON.stringify(payload));
  });
}

/** 10pm to 8am where they are: the alert still lands, but silently, like the app's own quiet hours. */
export function quietFor(timeZone: string | null | undefined, at = new Date()): boolean {
  let hour = at.getUTCHours();
  if (timeZone) {
    try {
      hour = Number(new Intl.DateTimeFormat("en-GB", { timeZone, hour: "numeric", hourCycle: "h23" }).format(at));
    } catch { /* unknown zone: UTC */ }
  }
  return hour >= 22 || hour < 8;
}

import { asLang, firstOf, pushText, type Lang } from "./pushText.js";

const someoneFor = (l: Lang) => ({ en: "Someone", es: "Alguien", "pt-BR": "Alguém", "pt-PT": "Alguém", pl: "Ktoś" } as const)[l];
function localFriendAlert(ev: FriendEvent, who: string, l: Lang) {
  return ev === "request" ? pushText.friendRequest(who, l) : ev === "yes" ? pushText.friendYes(who, l) : pushText.friendAdded(who, l);
}

export type FriendEvent = "request" | "yes" | "added";

const firstName = (n: string | null | undefined) => (n ?? "").trim().split(/\s+/)[0] || "Someone";

/** Same words as the app's own background check (Notify.swift), so it reads the same whichever one says it. */
export function friendAlert(ev: FriendEvent, fromName: string | null | undefined): { title: string; body: string } {
  const who = firstName(fromName);
  switch (ev) {
    case "request": return { title: `${who} wants to be friends on Chili`, body: "Say yes and you'll see each other's spots." };
    case "yes": return { title: `${who} said yes. See their spots.`, body: "Your maps just got bigger." };
    case "added": return { title: `${who} added you on Chili`, body: "Your maps are officially an item. Go and see where they've been." };
  }
}

export type Alert = { title: string; body: string };

/** The Showdown invite, in the app's voice. Opens the game when tapped. */
export function showdownInviteAlert(fromName: string | null | undefined): Alert {
  return { title: `${firstName(fromName)} started a Showdown. Join?`, body: "Swipe on the spots and the group lands on a winner. About two minutes." };
}

/** Apple refuses an alert over this many bytes. */
export const MAX_PAYLOAD = 4096;
/**
 * `mutable-content` lets the app fetch the picture before the alert shows (from 1.3.6). Older apps ignore both. If it
 * wouldn't fit, the words go alone.
 */
export function withPhoto<P extends { aps: object }>(payload: P, photo: string | null): P {
  if (!photo) return payload;
  const out = { ...payload, aps: { ...payload.aps, "mutable-content": 1 }, photo };
  return Buffer.byteLength(JSON.stringify(out)) <= MAX_PAYLOAD ? out : payload;
}

/**
 * Sends one alert to every phone `toUserId` has signed in on, if that phone has the Friends switch on (everything
 * we push comes from a friend). Quiet hours where they are make it silent, not absent. Apple's "this phone is
 * gone" answers remove the address. Never throws: a push is a nice-to-have, never a reason for a request to fail.
 */
export async function pushToUser(toUserId: string, alertIn: Alert | ((l: Lang) => Alert), opts: { thread: string; kind: string; collapseId: string; data?: Record<string, string>; anyPhone?: boolean; badge?: number; from?: string; photoOf?: string; friendNews?: boolean }): Promise<boolean> {
  if (!hasPush) return false;
  try {
    // A friend you muted: their alerts stop (they aren't told).
    if (opts.from && (await prisma.friendMute.findUnique({ where: { userId_mutedId: { userId: toUserId, mutedId: opts.from } } }))) return false;
    const group = alertGroup(opts.kind);
    const [to, tokens] = await Promise.all([
      prisma.user.findUnique({ where: { id: toUserId }, select: { timeZone: true } }),
      // anyPhone: Chili's own once-a-year moments (Hot Takes, New Year), which aren't friend news.
      // Each phone's own switches under Friends (requests, likes, comments, showdowns, lists).
      prisma.pushToken.findMany({ where: { userId: toUserId, ...(opts.anyPhone ? {} : { friends: true }), ...(opts.friendNews ? { friendNewsSince: { not: null } } : {}), ...(group ? { NOT: { offKinds: { has: group } } } : {}) }, select: { token: true, sandbox: true, locale: true } }),
    ]);
    if (!to || tokens.length === 0) return false;
    const quiet = quietFor(to.timeZone);
    // `friendNews`: only phones that leave friends' visits to the server; the rest say it themselves.
    // `photoOf`: the friend's visit this is about. Its photo goes along if they may see it.
    const photo = opts.photoOf ? await alertPhoto(toUserId, opts.photoOf) : null;
    // Each phone in the language its app is in (PushToken.locale; older apps: English, which they read).
    const payloadFor = (locale: string | null) => withPhoto({
      aps: {
        alert: typeof alertIn === "function" ? alertIn(asLang(locale)) : alertIn,
        "thread-id": opts.thread,
        // The red number on the icon (friend requests waiting); the app sets it right when it opens.
        ...(typeof opts.badge === "number" ? { badge: opts.badge } : {}),
        ...(quiet ? { "interruption-level": "passive" } : { sound: "default" }),
        // Hold it to answer without opening Chili. Older apps don't know the word and show the alert as it is.
        ...(opts.kind === "chat" ? { category: "chat" } : {}),
      },
      kind: opts.kind,
      ...(opts.data ?? {}),
    }, photo);
    const results = await Promise.all(tokens.map(async (t) => ({ t, r: await send(t.token, t.sandbox, payloadFor(t.locale), opts.collapseId) })));
    const isGone = (r: Sent) => r.status === 410 || (r.status === 400 && (r.reason === "BadDeviceToken" || r.reason === "DeviceTokenNotForTopic"));
    const gone = results.filter(({ r }) => isGone(r)).map(({ t }) => t.token);
    if (gone.length) await prisma.pushToken.deleteMany({ where: { token: { in: gone } } });
    for (const { r } of results) {
      if (r.status === 200 || isGone(r)) continue;
      console.warn(r.status === 403 ? `Apple refused our push key (${r.reason ?? ""}): check APNS_KEY_ID and APNS_KEY.`
                                    : `Push not delivered (${r.status} ${r.reason ?? ""})`);
    }
    return results.some(({ r }) => r.status === 200);
  } catch (e) {
    console.warn("Push failed:", e);
    return false;
  }
}

/** Which Friends sub-switch (PUT /me/push `kinds`) a push kind sits under. Null: only the Friends switch itself. */
export const ALERT_GROUPS = ["requests", "likes", "comments", "showdowns", "lists", "messages"] as const;
export type AlertGroup = (typeof ALERT_GROUPS)[number];
export function alertGroup(kind: string): AlertGroup | null {
  switch (kind) {
    case "friends": return "requests";
    case "chili": return "likes";
    case "comment": return "comments";
    case "showdown": return "showdowns";
    case "list": return "lists";
    case "chat": return "messages";
    default: return null;
  }
}

/**
 * Tells `toUserId`'s phones that `fromUserId` asked to be friends, said yes, or added them through their invite
 * link. Only phones with the Friends switch on. `invited`: they're new and came through your invite, which makes this
 * many people you've brought.
 */
export async function pushFriendEvent(toUserId: string, fromUserId: string, ev: FriendEvent, invited = 0): Promise<void> {
  // Activity keeps "said yes" and "added you" (a request is its own record until it's answered).
  if (ev === "yes" || ev === "added") await prisma.activityNote.create({ data: { userId: toUserId, kind: ev, byId: fromUserId } }).catch(() => {});
  if (!hasPush) return;
  try {
    const from = await prisma.user.findUnique({ where: { id: fromUserId }, select: { displayName: true } });
    if (!from) return;
    // Requests and chats still waiting for them: the icon's red number while the app is closed.
    const waiting = await waitingFor(toUserId);
    // Someone new, and a visit of yours with a name that could be theirs ("Aunty"): only you can say.
    const place = ev === "request" ? null : await unsurePlace(toUserId, fromUserId).catch(() => null);
    await pushToUser(toUserId, (l) => {
      const who = firstOf(from.displayName, l, someoneFor(l));
      if (place) return { ...localFriendAlert(ev, who, l), body: pushText.wereTheyThere(place, l) };
      return ev === "added" && invited > 0 ? pushText.friendJoined(who, invited, l) : localFriendAlert(ev, who, l);
    }, {
      thread: "friends", kind: "friends", collapseId: `friend-${ev}-${fromUserId}`,
      // 1.3.5 opens the right screen from these, not from the (now translated) title.
      data: { event: ev, userId: fromUserId },
      badge: waiting,
    });
  } catch (e) {
    console.warn("Friend push failed:", e);
  }
}

export type FollowEvent = "followed" | "followRequest" | "followYes";
const followOnce = slidingWindow(1, 24 * 3_600_000, "push.followOnce");

/**
 * Following news, for someone whose app knows about it (they've chosen public or private). Once a day per person, so
 * following and unfollowing over and over is one alert.
 */
export async function pushFollowEvent(toUserId: string, fromUserId: string, ev: FollowEvent): Promise<void> {
  try {
    if (!followOnce.take(`${ev}:${toUserId}:${fromUserId}`)) return;
    // A request is its own record until it's answered.
    if (ev !== "followRequest") await prisma.activityNote.create({ data: { userId: toUserId, kind: ev, byId: fromUserId } });
    const [to, from] = await Promise.all([
      prisma.user.findUnique({ where: { id: toUserId }, select: { account: true } }),
      prisma.user.findUnique({ where: { id: fromUserId }, select: { displayName: true } }),
    ]);
    if (!to?.account || !from) return;
    await pushToUser(toUserId, (l) => pushText[ev](firstOf(from.displayName, l, someoneFor(l)), l), {
      thread: "friends", kind: "friends", collapseId: `${ev}-${fromUserId}`, data: { event: ev, userId: fromUserId }, from: fromUserId,
    });
  } catch (e) {
    console.warn("Follow news failed:", (e as Error).message);
  }
}
