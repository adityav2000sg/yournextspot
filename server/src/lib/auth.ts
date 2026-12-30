import crypto from "node:crypto";
import jwt from "jsonwebtoken";
import type { Request, Response, NextFunction } from "express";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { bannedMay, CUT_OFF } from "./moderation.js";

const COOKIE_NAME = "yns_token";

export type AuthPayload = { userId: string; email: string; jti?: string; iat?: number; exp?: number; /** Set by requireAuth, never read from the token: what they share is out of sight (lib/social.ts). */ banned?: boolean };

/** Every token gets its own id (jti), so signing out on one phone can cancel just that sign-in. */
export function signToken(payload: AuthPayload, expiresIn: `${number}d` = "30d") {
  return jwt.sign({ userId: payload.userId, email: payload.email }, env.jwtSecret, { expiresIn, jwtid: crypto.randomUUID() });
}

export function issueToken(res: Response, payload: AuthPayload) {
  const token = signToken(payload);
  res.cookie(COOKIE_NAME, token, {
    httpOnly: true,
    secure: env.isProd,
    // Netlify and Railway use different sites in production. SameSite=None keeps
    // credentialed requests working there and in the Capacitor iOS shell.
    sameSite: env.isProd ? "none" : "lax",
    maxAge: 30 * 24 * 60 * 60 * 1000,
    path: "/",
  });
}

export function clearToken(res: Response) {
  res.clearCookie(COOKIE_NAME, {
    path: "/",
    secure: env.isProd,
    sameSite: env.isProd ? "none" : "lax",
  });
}

/** The token alone, which may be from a cancelled sign-in: routes ask requireAuth or liveAuth. */
export function readToken(req: Request): AuthPayload | null {
  // The native iOS app sends "Authorization: Bearer <token>"; the web app uses the cookie.
  const header = req.headers.authorization;
  const bearer = header?.startsWith("Bearer ") ? header.slice(7).trim() : undefined;
  const raw = bearer || req.cookies?.[COOKIE_NAME];
  if (!raw) return null;
  try {
    return jwt.verify(raw, env.jwtSecret) as AuthPayload;
  } catch {
    return null;
  }
}

// Whether each signed-in account still exists, and from when its sign-ins count ("Sign out everywhere"),
// remembered for a minute so most requests skip the lookup.
const ACCOUNT_TTL_MS = 60_000;
const accounts = new Map<string, { exists: boolean; banned: boolean; validAfter: number; at: number }>();

async function account(userId: string) {
  const now = Date.now();
  const hit = accounts.get(userId);
  if (hit && now - hit.at < ACCOUNT_TTL_MS) return hit;
  const u = await prisma.user.findUnique({ where: { id: userId }, select: { id: true, tokensValidAfter: true, bannedAt: true } });
  const row = { exists: Boolean(u), banned: Boolean(u?.bannedAt), validAfter: u?.tokensValidAfter ? u.tokensValidAfter.getTime() : 0, at: now };
  if (accounts.size > 50_000) accounts.clear();
  accounts.set(userId, row);
  return row;
}

/** Call when an account is deleted, so its tokens stop working straight away on this server. */
export function forgetAccount(userId: string) {
  accounts.set(userId, { exists: false, banned: false, validAfter: 0, at: Date.now() });
}

/** Call when somebody is banned or let back, so it counts from their next tap. */
export function forgetStanding(userId: string) {
  accounts.delete(userId);
}

// Cancelled single sign-ins, by token id. Checked against the table, remembered a minute either way.
const revoked = new Map<string, { yes: boolean; at: number }>();
async function isRevoked(jti: string) {
  const now = Date.now();
  const hit = revoked.get(jti);
  if (hit && (hit.yes || now - hit.at < ACCOUNT_TTL_MS)) return hit.yes;
  const yes = Boolean(await prisma.revokedToken.findUnique({ where: { jti }, select: { jti: true } }));
  if (revoked.size > 100_000) revoked.clear();
  revoked.set(jti, { yes, at: now });
  return yes;
}

/** Signing out on one phone: that token stops working (on this server at once). Old tokens without an id can't be. */
export async function revokeSignIn(auth: AuthPayload) {
  if (!auth.jti) return false;
  const expiresAt = new Date((auth.exp ?? Math.floor(Date.now() / 1000) + 180 * 86400) * 1000);
  await prisma.revokedToken.upsert({ where: { jti: auth.jti }, create: { jti: auth.jti, expiresAt }, update: {} });
  revoked.set(auth.jti, { yes: true, at: Date.now() });
  return true;
}

/** "Sign out everywhere": every token issued up to now stops working. The caller hands this phone a new one. */
export async function revokeAllTokens(userId: string) {
  // Whole seconds, a second back: a token's iat is in seconds, and the new one for this phone must count.
  const at = new Date(Math.floor(Date.now() / 1000) * 1000);
  await prisma.user.update({ where: { id: userId }, data: { tokensValidAfter: at } });
  accounts.delete(userId);   // read again on the next request
  return at;
}

/** Tidy-up: cancelled tokens past their expiry can go. */
export async function pruneRevokedTokens() {
  return (await prisma.revokedToken.deleteMany({ where: { expiresAt: { lt: new Date() } } })).count;
}

/** A valid token isn't enough: the account behind it must still exist (tokens outlive deleted accounts), and the sign-in not be cancelled. */
async function check(req: Request): Promise<{ auth: AuthPayload } | { error: string }> {
  const auth = readToken(req);
  if (!auth || typeof auth.userId !== "string" || !auth.userId) return { error: "Not signed in." };
  const a = await account(auth.userId);
  if (!a.exists) return { error: "Not signed in." };
  // Issued before "Sign out everywhere" (iat is in whole seconds, as is the cut-off).
  if (a.validAfter && (typeof auth.iat !== "number" || auth.iat * 1000 < a.validAfter)) return { error: "Signed out." };
  if (auth.jti && (await isRevoked(auth.jti))) return { error: "Signed out." };
  return { auth: { ...auth, banned: a.banned } };
}

/** Who is asking, for pages that also work signed out. The same checks as requireAuth, and null instead of a refusal. */
export async function liveAuth(req: Request): Promise<AuthPayload | null> {
  const c = await check(req);
  return "auth" in c ? c.auth : null;
}

export async function requireAuth(req: Request, res: Response, next: NextFunction) {
  const c = await check(req);
  if ("error" in c) return res.status(401).json({ error: c.error });
  if (c.auth.banned && !bannedMay(req.method, req.originalUrl)) return res.status(403).json(CUT_OFF);
  (req as Request & { auth: AuthPayload }).auth = c.auth;
  next();
}
