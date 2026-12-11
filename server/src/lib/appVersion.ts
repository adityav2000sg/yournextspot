import { env } from "../env.js";

/**
 * Must-update: once a new Chili version is live on the App Store, every older app shows one screen,
 * "Update Chili to keep going", with a button to the App Store (apps from 1.3 (38) read `minVersion` from /me).
 *
 * The version comes from Apple's public lookup, checked at most every 10 minutes. A release only counts after
 * FORCE_UPDATE_GRACE_MIN minutes (default 30), so nobody is locked out while their App Store hasn't caught up yet.
 * FORCE_STORE_UPDATE=off stops it without a new build; MIN_APP_VERSION forces a floor by hand.
 */
const APP_ID = "6843389615";
const EVERY_MS = 10 * 60_000;

type Store = { version: string; released: Date };
let store: Store | null = null;
let checkedAt = 0;
let inFlight: Promise<void> | null = null;

/** "1.10" is newer than "1.9". */
export function newer(a: string, b: string) {
  const x = a.split(".").map((n) => parseInt(n, 10) || 0);
  const y = b.split(".").map((n) => parseInt(n, 10) || 0);
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    const p = x[i] ?? 0, q = y[i] ?? 0;
    if (p !== q) return p > q;
  }
  return false;
}

/** The lowest version allowed to keep working, or null when any version is fine. Pure, for tests. */
export function pickMinVersion(opts: { floor: string; force: boolean; graceMin: number; store: Store | null; now: number }): string | null {
  const floor = opts.floor.trim() || null;
  const live = opts.force && opts.store && opts.now - opts.store.released.getTime() >= opts.graceMin * 60_000 ? opts.store.version : null;
  if (floor && live) return newer(floor, live) ? floor : live;
  return floor ?? live;
}

async function refresh() {
  try {
    // Apple's lookup sits behind a CDN that can serve the old version for many hours after a release
    // (1.3 went live 10 Dec 20:44 UTC; this URL still said 1.2 seven hours later). A throwaway query
    // parameter gets a fresh answer every time.
    const url = `https://itunes.apple.com/lookup?id=${APP_ID}&country=${env.appStoreCountry}&_=${Date.now()}`;
    const r = await fetch(url, { headers: { "Cache-Control": "no-cache" }, signal: AbortSignal.timeout(5000) });
    if (!r.ok) return;
    const j = (await r.json()) as { results?: { version?: string; currentVersionReleaseDate?: string }[] };
    const a = j.results?.[0];
    if (a?.version && /^\d+(\.\d+)*$/.test(a.version)) {
      const released = new Date(a.currentVersionReleaseDate ?? Date.now());
      store = { version: a.version, released: isNaN(released.getTime()) ? new Date() : released };
    }
  } catch {
    // Apple slow or down: keep what we had. Never block anyone because a lookup failed.
  } finally {
    checkedAt = Date.now();
  }
}

/** Kicks off a lookup when the last one is stale; never waits for it. */
function freshen() {
  if (inFlight || Date.now() - checkedAt < EVERY_MS) return;
  inFlight = refresh().finally(() => { inFlight = null; });
}

export function minAppVersion(now = Date.now()): string | null {
  freshen();
  return pickMinVersion({ floor: env.minAppVersion, force: env.forceStoreUpdate, graceMin: env.forceUpdateGraceMin, store, now });
}

export function appVersionStatus() {
  return { minVersion: minAppVersion(), storeVersion: store?.version ?? null, released: store?.released ?? null, forcing: env.forceStoreUpdate };
}

/** For startup: look once so the first /me already knows. */
export async function primeAppVersion() {
  if (!checkedAt) await refresh();
}
