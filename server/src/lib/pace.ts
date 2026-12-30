import type { RequestHandler } from "express";
import { readToken } from "./auth.js";
import { sendAdminEmail } from "./email.js";
import { slidingWindow, TOO_MANY } from "./rateLimit.js";

/**
 * The same two limits on every address, above each route's own: how fast one account (or, signed out, one connection)
 * may ask, and how many pieces one request may be made of. Nobody using the app comes near either.
 */
const PER_MINUTE = 1500;
const perAccount = slidingWindow(PER_MINUTE, 60_000);
// Many phones can share one connection (a mobile network, an office), so signed-out requests get more room.
const perConnection = slidingWindow(PER_MINUTE * 2, 60_000);
const told = slidingWindow(1, 24 * 3_600_000);
const letters = slidingWindow(5, 24 * 3_600_000);

export const tooFast: RequestHandler = (req, res, next) => {
  const id = readToken(req)?.userId;
  const ok = id ? perAccount.take(id) : perConnection.take(req.ip || "unknown");
  if (ok) return next();
  const who = id ? `account ${id}` : "one connection, not signed in";
  if (told.take(id ?? req.ip ?? "unknown")) {
    console.warn(`[pace] ${who} asked more than ${id ? PER_MINUTE : PER_MINUTE * 2} times in a minute and was slowed down.`);
    if (letters.take("all")) void sendAdminEmail("Something is asking Chili too fast", `More requests in a minute than a person can make came from ${who}. They're being refused until it slows down. If it goes on, ban the account from Reports, or look at the server's logs in Railway.`).catch(() => {});
  }
  res.set("Retry-After", "60").status(429).json(TOO_MANY);
};

const MAX_LIST = 20_000, MAX_PIECES = 200_000;
/** Whether a parsed body is made of more lists and values than any screen sends. */
export function isTooMany(body: unknown): boolean {
  const left: unknown[] = [body];
  let pieces = 0;
  while (left.length) {
    const v = left.pop();
    if (typeof v !== "object" || v === null) continue;
    const inside = Array.isArray(v) ? v : Object.values(v);
    if (inside.length > MAX_LIST || (pieces += inside.length) > MAX_PIECES) return true;
    for (const x of inside) if (typeof x === "object" && x !== null) left.push(x);
  }
  return false;
}
export const tooManyPieces: RequestHandler = (req, res, next) =>
  isTooMany(req.body) ? void res.status(413).json({ error: "That's too big to send." }) : next();
