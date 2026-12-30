import { SignJWT, importPKCS8 } from "jose";
import { env } from "../env.js";
import { spend } from "./gemini.js";
import type { Kind } from "./archetype.js";

/**
 * Place search as you type for the web (the /type page), where there is no MapKit on a phone to ask.
 * Apple Maps Server API first, like the app: free up to 25,000 calls a day, and it needs APPLE_MAPS_KEY_ID and
 * APPLE_MAPS_KEY (a Maps key from the Apple Developer account, the .p8's text) in Railway. Until those are set it
 * falls back to Google's autocomplete with the key the app's fallback already uses, capped per day so it stays
 * inside Google's free allowance (TYPE_SEARCH_DAILY_CAP, default 300, about 9,000 a month of 10,000 free).
 * Nothing typed is stored.
 */
export type WebPlace = {
  name: string;
  /** The line under the name: street and city, as the map gives it. */
  where: string;
  city: string;
  country: string;
  lat?: number;
  lng?: number;
  /** Known at once from Google; from Apple only after `placeKind`. */
  kind?: Kind;
  /** Apple: what to ask for the kind (a /v1/search path). */
  ref?: string;
};
export type Found = { places: WebPlace[]; by: "apple" | "google" | null };

const APPLE = "https://maps-api.apple.com";
const GOOGLE_CAP = Number(process.env.TYPE_SEARCH_DAILY_CAP ?? 300);
const appleKeyId = () => process.env.APPLE_MAPS_KEY_ID ?? "";
const appleKey = () => (process.env.APPLE_MAPS_KEY ?? "").replace(/\\n/g, "\n");
export const appleMapsOn = () => !!appleKeyId() && !!appleKey();
export const webSearchOn = () => appleMapsOn() || !!env.googlePlacesKey;

/** Where to look first when all we know is the browser's time zone. Rough, and only a nudge: a city typed wins. */
const ZONES: Record<string, [number, number]> = {
  "Asia/Singapore": [1.29, 103.85], "Asia/Dubai": [25.2, 55.27], "Europe/London": [51.51, -0.12], "America/New_York": [40.71, -74.0],
  "America/Los_Angeles": [34.05, -118.24], "America/Chicago": [41.88, -87.63], "Asia/Hong_Kong": [22.3, 114.17], "Asia/Kolkata": [19.07, 72.87],
  "Asia/Tokyo": [35.68, 139.76], "Asia/Seoul": [37.57, 126.98], "Asia/Bangkok": [13.75, 100.5], "Asia/Kuala_Lumpur": [3.14, 101.69],
  "Asia/Jakarta": [-6.2, 106.82], "Asia/Manila": [14.6, 120.98], "Australia/Sydney": [-33.87, 151.21], "Australia/Melbourne": [-37.81, 144.96],
  "Europe/Paris": [48.86, 2.35], "Europe/Madrid": [40.42, -3.7], "Europe/Lisbon": [38.72, -9.14], "Europe/Warsaw": [52.23, 21.01],
  "Europe/Berlin": [52.52, 13.4], "Europe/Rome": [41.9, 12.5], "Europe/Amsterdam": [52.37, 4.9], "Europe/Istanbul": [41.01, 28.98],
  "Asia/Riyadh": [24.71, 46.68], "Asia/Qatar": [25.29, 51.53], "America/Sao_Paulo": [-23.55, -46.63], "America/Mexico_City": [19.43, -99.13],
  "America/Toronto": [43.65, -79.38],
};

/** "lat,lng" from the page (the place they picked before), else the time zone's city, else nowhere. */
export function nearFrom(near: unknown, tz: unknown): [number, number] | null {
  const m = typeof near === "string" ? /^(-?\d{1,2}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)$/.exec(near) : null;
  if (m && Math.abs(Number(m[1])) <= 90 && Math.abs(Number(m[2])) <= 180) return [Number(m[1]), Number(m[2])];
  return typeof tz === "string" && Object.hasOwn(ZONES, tz) ? ZONES[tz] : null;
}

const APPLE_KIND: Record<string, Kind> = { Cafe: "coffee", Bakery: "coffee", Brewery: "bar", Winery: "bar", Nightlife: "bar" };
export const kindFromApple = (category: unknown): Kind => (typeof category === "string" && APPLE_KIND[category]) || "restaurant";
export function kindFromGoogle(types: unknown): Kind {
  const t = Array.isArray(types) ? types.map(String) : [];
  if (t.some((x) => /^(bar|pub|wine_bar|cocktail_bar|night_club|brewery|brewpub|winery|beer_garden)$/.test(x))) return "bar";
  if (t.some((x) => /^(cafe|coffee_shop|coffee_stand|coffee_roastery|tea_house|bakery)$/.test(x))) return "coffee";
  return "restaurant";
}
const FOOD = /restaurant|cafe|coffee|bar$|pub$|bakery|brewery|winery|night_club|food|tea_house|bistro|diner|deli|_shop$/;

type AppleResult = { completionUrl?: string; displayLines?: string[]; location?: { lat?: number; lng?: number }; structuredAddress?: { locality?: string; administrativeArea?: string } };

/** Apple's suggestions, without the "Search Nearby" rows, which are searches, not places. */
export function fromApple(body: unknown): WebPlace[] {
  const rows = (body as { results?: AppleResult[] } | null)?.results;
  if (!Array.isArray(rows)) return [];
  return rows
    .filter((r) => r?.location?.lat != null && r.location.lng != null && typeof r.displayLines?.[0] === "string" && r.displayLines[0].trim())
    .map((r) => {
      const where = (r.displayLines![1] ?? "").trim();
      return {
        name: r.displayLines![0].trim(), where,
        city: r.structuredAddress?.locality ?? r.structuredAddress?.administrativeArea ?? "",
        // Apple puts the country last on the address line.
        country: where.split(",").pop()?.trim() ?? "",
        lat: r.location!.lat!, lng: r.location!.lng!,
        ...(typeof r.completionUrl === "string" && r.completionUrl.startsWith("/v1/search?") ? { ref: r.completionUrl } : {}),
      };
    })
    .slice(0, 6);
}

const STREET = /\d|\b(road|rd|street|st|avenue|ave|lane|ln|drive|dr|boulevard|blvd|way|square|plaza|quay|jalan|jl|via|rue|calle|rua|gasse|stra(ss|\u00df)e|soi|mall|floor|level|tower|building)\b|(stra(ss|\u00df)e|gasse|weg|platz)$/i;

/**
 * City and country from Google's address line, which has no fields of its own. The line ends on the country;
 * parts are split by commas, or by " - " in the Gulf ("Al Wasl Road - Dubai - United Arab Emirates"). The city is
 * the last part before the country that isn't a state code or a street; a city state ("North Bridge Road,
 * Singapore") is its own city.
 */
export function cityAndCountry(where: string): { city: string; country: string } {
  const parts = where.split(/\s*,\s*|\s+-\s+/).map((s) => s.trim()).filter(Boolean);
  const country = parts.pop() ?? "";
  while (parts.length && /^[A-Z]{2,3}$/.test(parts[parts.length - 1])) parts.pop();
  const last = (parts.pop() ?? "").replace(/\s+[A-Z]{2,3}(\s+\d+)?$/, "");
  return { city: last && !STREET.test(last) ? last : country, country };
}

type GoogleRow = { placePrediction?: { types?: string[]; structuredFormat?: { mainText?: { text?: string }; secondaryText?: { text?: string } } } };

/** Google's suggestions: places to eat and drink first, anything else after them, never dropped. */
export function fromGoogle(body: unknown): WebPlace[] {
  const rows = (body as { suggestions?: GoogleRow[] } | null)?.suggestions;
  if (!Array.isArray(rows)) return [];
  const out = rows.flatMap((r) => {
    const p = r?.placePrediction, name = p?.structuredFormat?.mainText?.text?.trim();
    if (!p || !name) return [];
    const where = p.structuredFormat?.secondaryText?.text?.trim() ?? "";
    const food = (p.types ?? []).some((t) => FOOD.test(t));
    return [{ food, place: { name, where, ...cityAndCountry(where), kind: kindFromGoogle(p.types) } as WebPlace }];
  });
  return [...out.filter((x) => x.food), ...out.filter((x) => !x.food)].map((x) => x.place).slice(0, 6);
}

let access: { token: string; until: number } | null = null;
async function appleAccess(): Promise<string> {
  if (access && access.until > Date.now() + 60_000) return access.token;
  const key = await importPKCS8(appleKey(), "ES256");
  const jwt = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: appleKeyId(), typ: "JWT" })
    .setIssuer(env.appleTeamId).setIssuedAt().setExpirationTime("10m").sign(key);
  const r = await fetch(`${APPLE}/v1/token`, { headers: { Authorization: `Bearer ${jwt}` }, signal: AbortSignal.timeout(5000) });
  if (!r.ok) throw new Error(`apple maps token ${r.status}`);
  const d = (await r.json()) as { accessToken?: string; expiresInSeconds?: number };
  if (!d.accessToken) throw new Error("apple maps token empty");
  access = { token: d.accessToken, until: Date.now() + (d.expiresInSeconds ?? 600) * 1000 };
  return access.token;
}

const cache = new Map<string, { at: number; found: Found }>();
const remember = (key: string, found: Found) => {
  cache.set(key, { at: Date.now(), found });
  if (cache.size > 3000) cache.delete(cache.keys().next().value!);
  return found;
};

export async function findPlaces(q: string, near: [number, number] | null): Promise<Found> {
  const key = `${q.toLowerCase()}|${near ? near.map((n) => n.toFixed(1)).join(",") : ""}`;
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < 86_400_000) return hit.found;
  try {
    if (appleMapsOn()) {
      const u = new URLSearchParams({ q, resultTypeFilter: "Poi", lang: "en-US" });
      if (near) u.set("searchLocation", near.join(","));
      const r = await fetch(`${APPLE}/v1/searchAutocomplete?${u}`, { headers: { Authorization: `Bearer ${await appleAccess()}` }, signal: AbortSignal.timeout(5000) });
      if (r.status === 401) access = null;
      if (!r.ok) throw new Error(`apple maps ${r.status}`);
      return remember(key, { places: fromApple(await r.json()), by: "apple" });
    }
    if (env.googlePlacesKey && (await spend("type-search", GOOGLE_CAP))) {
      const r = await fetch("https://places.googleapis.com/v1/places:autocomplete", {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey },
        body: JSON.stringify({ input: q, ...(near ? { locationBias: { circle: { center: { latitude: near[0], longitude: near[1] }, radius: 50_000 } } } : {}) }),
        signal: AbortSignal.timeout(5000),
      });
      if (!r.ok) throw new Error(`google autocomplete ${r.status}`);
      return remember(key, { places: fromGoogle(await r.json()), by: "google" });
    }
  } catch (e) {
    console.warn("type search:", (e as Error).message);
  }
  return { places: [], by: null };
}

/** Restaurant, café or bar for a place Apple suggested (one more call, made only for the place they pick). */
export async function placeKind(ref: string): Promise<Kind | null> {
  if (!appleMapsOn() || !ref.startsWith("/v1/search?") || ref.length > 2000) return null;
  try {
    const r = await fetch(`${APPLE}${ref}`, { headers: { Authorization: `Bearer ${await appleAccess()}` }, signal: AbortSignal.timeout(5000) });
    if (!r.ok) return null;
    const d = (await r.json()) as { results?: { poiCategory?: string }[] };
    return kindFromApple(d.results?.[0]?.poiCategory);
  } catch {
    return null;
  }
}
