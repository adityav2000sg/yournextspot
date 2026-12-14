import jwt from "jsonwebtoken";
import type { Request, Response, NextFunction } from "express";
import { env } from "../env.js";
import { prisma } from "../prisma.js";

const COOKIE_NAME = "yns_token";

export type AuthPayload = { userId: string; email: string };

export function signToken(payload: AuthPayload, expiresIn: `${number}d` = "30d") {
  return jwt.sign(payload, env.jwtSecret, { expiresIn });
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

// Whether each signed-in account still exists, remembered for a minute so most requests skip the lookup.
const ACCOUNT_TTL_MS = 60_000;
const accounts = new Map<string, { exists: boolean; at: number }>();

async function accountExists(userId: string) {
  const now = Date.now();
  const hit = accounts.get(userId);
  if (hit && now - hit.at < ACCOUNT_TTL_MS) return hit.exists;
  const exists = Boolean(await prisma.user.findUnique({ where: { id: userId }, select: { id: true } }));
  if (accounts.size > 50_000) accounts.clear();
  accounts.set(userId, { exists, at: now });
  return exists;
}

/** Call when an account is deleted, so its tokens stop working straight away on this server. */
export function forgetAccount(userId: string) {
  accounts.set(userId, { exists: false, at: Date.now() });
}

/** A valid token isn't enough: the account behind it must still exist (tokens outlive deleted accounts). */
export async function requireAuth(req: Request, res: Response, next: NextFunction) {
  const auth = readToken(req);
  if (!auth || typeof auth.userId !== "string" || !auth.userId) return res.status(401).json({ error: "Not signed in." });
  if (!(await accountExists(auth.userId))) return res.status(401).json({ error: "Not signed in." });
  (req as Request & { auth: AuthPayload }).auth = auth;
  next();
}
