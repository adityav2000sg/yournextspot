import crypto from "node:crypto";
import { SignJWT, importPKCS8 } from "jose";
import { env } from "../env.js";

/**
 * Sign in with Apple, the part App Review checks (guideline 5.1.1(v)): when someone deletes their account we
 * revoke Apple's link to Chili. At sign-in the app sends Apple's one-time authorization code; we swap it for a
 * refresh token (kept encrypted) and revoke that token on Delete account.
 *
 * Needs APPLE_SIGNIN_KEY_ID and APPLE_SIGNIN_PRIVATE_KEY (a "Sign in with Apple" key from the developer account).
 * Without them everything still works; we just can't revoke.
 */
export const appleRevokeReady = () => Boolean(env.appleSigninKeyId && env.appleSigninPrivateKey);

async function clientSecret(clientId: string) {
  const key = await importPKCS8(env.appleSigninPrivateKey, "ES256");
  return new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: env.appleSigninKeyId })
    .setIssuer(env.appleTeamId)
    .setIssuedAt()
    .setExpirationTime("10m")
    .setAudience("https://appleid.apple.com")
    .setSubject(clientId)
    .sign(key);
}

// AES-256-GCM with a key derived from the server's JWT secret.
const cipherKey = () => crypto.createHash("sha256").update("apple-refresh|" + env.jwtSecret).digest();

export function sealToken(token: string) {
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv("aes-256-gcm", cipherKey(), iv);
  const body = Buffer.concat([c.update(token, "utf8"), c.final()]);
  return [iv, c.getAuthTag(), body].map((b) => b.toString("base64url")).join(".");
}

export function openToken(sealed: string) {
  const [iv, tag, body] = sealed.split(".").map((s) => Buffer.from(s, "base64url"));
  const d = crypto.createDecipheriv("aes-256-gcm", cipherKey(), iv);
  d.setAuthTag(tag);
  return Buffer.concat([d.update(body), d.final()]).toString("utf8");
}

/** Swaps the app's one-time authorization code for a refresh token. Null if not set up or Apple says no. */
export async function exchangeCode(code: string, clientId: string): Promise<string | null> {
  if (!appleRevokeReady()) return null;
  try {
    const r = await fetch("https://appleid.apple.com/auth/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: clientId,
        client_secret: await clientSecret(clientId),
        code,
        grant_type: "authorization_code",
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!r.ok) {
      console.warn("Apple code exchange failed:", r.status, (await r.text()).slice(0, 200));
      return null;
    }
    const j = (await r.json()) as { refresh_token?: string };
    return j.refresh_token ?? null;
  } catch (e) {
    console.warn("Apple code exchange error:", e);
    return null;
  }
}

/** Revokes a refresh token. Best effort: account deletion goes ahead either way. */
export async function revokeToken(token: string, clientId: string): Promise<boolean> {
  if (!appleRevokeReady()) return false;
  try {
    const r = await fetch("https://appleid.apple.com/auth/revoke", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: clientId,
        client_secret: await clientSecret(clientId),
        token,
        token_type_hint: "refresh_token",
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!r.ok) console.warn("Apple revoke failed:", r.status, (await r.text()).slice(0, 200));
    return r.ok;
  } catch (e) {
    console.warn("Apple revoke error:", e);
    return false;
  }
}
