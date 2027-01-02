import { Router } from "express";
import { SignJWT, importPKCS8 } from "jose";
import { env } from "../env.js";

/**
 * Apple's map on Android. Apple's terms let its map data be shown only on Apple's own map (Developer Program License
 * Agreement, Attachment 6, 2.4), and let MapKit JS run in an app on other hardware (1.2). So the Android app draws
 * Apple's map with MapKit JS in a web view, and searches Apple's places through it, exactly as the iPhone does with
 * MapKit. MapKit JS needs a short-lived token signed with a Maps key from the Apple Developer account:
 *   APPLE_MAPKIT_KEY_ID and APPLE_MAPKIT_KEY (the .p8's text), or the Maps Server API's APPLE_MAPS_KEY_ID and
 *   APPLE_MAPS_KEY when that same key has MapKit JS turned on.
 * The token only works from the app's own page (origin below), so a copy of it is no use on a website. With no key, or
 * with MAPKIT_ANDROID=0, the answer says off and the app keeps its own map.
 */
export const mapkitRouter = Router();

/** Where the Android app serves its map page from (androidx.webkit's WebViewAssetLoader). */
export const ANDROID_ORIGIN = "https://appassets.androidplatform.net";

const keyId = () => process.env.APPLE_MAPKIT_KEY_ID || process.env.APPLE_MAPS_KEY_ID || "";
const keyText = () => (process.env.APPLE_MAPKIT_KEY || process.env.APPLE_MAPS_KEY || "").replace(/\\n/g, "\n");
export const mapkitOn = () => process.env.MAPKIT_ANDROID !== "0" && !!keyId() && !!keyText();

/** Half an hour: the page asks again before it runs out. */
const LIFE_SECONDS = 30 * 60;
let made: { token: string; until: number } | null = null;

export async function mapkitToken(now = Date.now()): Promise<{ token: string; until: number } | null> {
  if (!mapkitOn()) return null;
  if (made && made.until - now > 5 * 60_000) return made;
  const key = await importPKCS8(keyText(), "ES256");
  const iat = Math.floor(now / 1000);
  const token = await new SignJWT({ origin: ANDROID_ORIGIN })
    .setProtectedHeader({ alg: "ES256", kid: keyId(), typ: "JWT" })
    .setIssuer(env.appleTeamId).setIssuedAt(iat).setExpirationTime(iat + LIFE_SECONDS).sign(key);
  made = { token, until: (iat + LIFE_SECONDS) * 1000 };
  return made;
}

// No sign-in needed: the map shows before anyone has an account, as on the iPhone.
mapkitRouter.get("/mapkit/token", async (_req, res) => {
  res.set("Cache-Control", "private, no-store");
  try {
    const t = await mapkitToken();
    if (!t) return res.json({ on: false });
    res.json({ on: true, token: t.token, until: new Date(t.until).toISOString() });
  } catch (e) {
    console.error("mapkit token:", (e as Error).message);
    res.json({ on: false });
  }
});
