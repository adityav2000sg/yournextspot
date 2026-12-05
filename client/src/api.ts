import { Capacitor, CapacitorHttp } from "@capacitor/core";
import type {
  Spot,
  Me,
  Review,
  LockerDetail,
  LockerSummary,
  VisitEntry,
  PassportPlace,
  GoogleListing,
  Category,
  Tier,
  ConciergeResponse,
  SpotPhoto,
} from "./types";
import {
  filterStaticSpots,
  staticAreas,
  staticConcierge,
  staticRandom,
  staticSpot,
} from "./lib/staticCatalog";

const CONFIGURED_BASE = String(import.meta.env.VITE_API_BASE ?? "").trim().replace(/\/$/, "");
const native = Capacitor.isNativePlatform();
const siteOrigin = import.meta.env.VITE_NATIVE_ORIGIN || "https://yournextspot.netlify.app";
const BASE = native ? new URL(CONFIGURED_BASE || "/api", siteOrigin).href : CONFIGURED_BASE || "/api";

export const apiStatus = {
  configured: import.meta.env.DEV || Boolean(CONFIGURED_BASE),
  /**
   * True once a configured backend call has failed and the bundled catalogue
   * was served in its place. Without this, a completely unreachable API is
   * indistinguishable from a working one returning weak results.
   */
  degraded: false,
};

/**
 * Read-only endpoints fall back to the catalogue bundled into the build so the
 * site still browses without a backend. That is intentional when the API was
 * never configured -- but when it IS configured, falling back silently hides a
 * broken deployment. Log loudly and flag it in that case.
 */
function offlineFallback<T>(label: string, compute: () => T) {
  return (error: unknown): T => {
    if (apiStatus.configured) {
      apiStatus.degraded = true;
      console.warn(
        `[api] ${label} failed against ${BASE}; serving the bundled catalogue instead. ` +
          `These results are not live.`,
        error
      );
    }
    return compute();
  };
}

function backendUnavailable<T>(): Promise<T> {
  return Promise.reject(
    new Error("Member sign-in is not connected on this deployment yet.")
  );
}

function responseDeadline(milliseconds: number) {
  return typeof AbortSignal !== "undefined" && typeof AbortSignal.timeout === "function"
    ? AbortSignal.timeout(milliseconds)
    : undefined;
}

async function http<T>(path: string, init?: RequestInit): Promise<T> {
  if (native) {
    const result = await CapacitorHttp.request({
      url: BASE + path, method: init?.method ?? "GET",
      headers: { "Content-Type": "application/json" },
      data: typeof init?.body === "string" ? JSON.parse(init.body) : undefined,
      connectTimeout: 5500, readTimeout: 8000,
    });
    if (result.status >= 400 || (result.status !== 204 && typeof result.data !== "object")) {
      throw new Error(result.data?.error || "The service is temporarily unavailable.");
    }
    return result.data as T;
  }
  const res = await fetch(BASE + path, {
    credentials: "include",
    headers: { "Content-Type": "application/json" },
    signal: responseDeadline(8000),
    ...init,
  });
  if (!res.ok) {
    let message = `Request failed (${res.status})`;
    try {
      const body = await res.json();
      if (body?.error) message = body.error;
    } catch {
      /* ignore */
    }
    throw new Error(message);
  }
  if (res.status === 204) return undefined as T;
  if (!res.headers.get("content-type")?.includes("application/json")) {
    throw new Error("The service is not connected. You can still use the Singapore guide and device passport.");
  }
  return res.json() as Promise<T>;
}

export interface SpotQuery {
  category?: Category | "all";
  tier?: Tier | "all";
  area?: string | "all";
  price?: string | "all";
  search?: string;
  visited?: "all" | "reviewed" | "wishlist";
}

export interface SaveToLockersBody {
  lockerIds?: string[];
  newLockerName?: string;
  newLockerDescription?: string;
}

export interface VisitBody {
  visitDate: string;
  rating: number | null;
  note?: string | null;
  favoriteItem?: string | null;
  companion?: string | null;
  wouldReturn: boolean | null;
}

export const api = {
  spots(q: SpotQuery = {}): Promise<Spot[]> {
    const params = new URLSearchParams();
    Object.entries(q).forEach(([k, v]) => {
      if (v && v !== "all") params.set(k, String(v));
    });
    const qs = params.toString();
    if (!apiStatus.configured) return Promise.resolve(filterStaticSpots(q));
    return http<Spot[]>(`/spots${qs ? `?${qs}` : ""}`).catch(
      offlineFallback("spots", () => filterStaticSpots(q))
    );
  },

  spot(slug: string): Promise<Spot> {
    if (!apiStatus.configured) return Promise.resolve().then(() => staticSpot(slug));
    return http<Spot>(`/spots/${slug}`).catch(
      offlineFallback(`spot ${slug}`, () => staticSpot(slug))
    );
  },

  areas(): Promise<string[]> {
    if (!apiStatus.configured) return Promise.resolve(staticAreas());
    return http<string[]>(`/areas`).catch(offlineFallback("areas", () => staticAreas()));
  },

  random(q: SpotQuery = {}): Promise<Spot> {
    const params = new URLSearchParams();
    Object.entries(q).forEach(([k, v]) => {
      if (v && v !== "all") params.set(k, String(v));
    });
    const qs = params.toString();
    if (!apiStatus.configured) return Promise.resolve(staticRandom(q));
    return http<Spot>(`/random${qs ? `?${qs}` : ""}`).catch(
      offlineFallback("random", () => staticRandom(q))
    );
  },

  concierge(prompt: string, excludeSlugs: string[] = []): Promise<ConciergeResponse> {
    if (!apiStatus.configured) return Promise.resolve(staticConcierge(prompt, excludeSlugs));
    return http<ConciergeResponse>(`/concierge`, {
      method: "POST",
      body: JSON.stringify({ prompt, excludeSlugs }),
      signal: responseDeadline(4_800),
    }).catch(offlineFallback("concierge", () => staticConcierge(prompt, excludeSlugs)));
  },

  // ---- auth ----
  me(): Promise<{ user: Me | null }> {
    if (!apiStatus.configured) return Promise.resolve({ user: null });
    return http<{ user: Me | null }>(`/auth/me`);
  },
  requestOtp(email: string): Promise<{ delivered: boolean; devCode?: string }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/auth/request-otp`, {
      method: "POST",
      body: JSON.stringify({ email }),
    });
  },
  verifyOtp(email: string, code: string): Promise<{ user: Me }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/auth/verify-otp`, {
      method: "POST",
      body: JSON.stringify({ email, code }),
    });
  },
  logout(): Promise<void> {
    if (!apiStatus.configured) return Promise.resolve();
    return http(`/auth/logout`, { method: "POST" });
  },
  updateMe(body: { displayName?: string | null }): Promise<{ user: Me }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/auth/me`, {
      method: "PATCH",
      body: JSON.stringify(body),
    });
  },
  deleteAccount(): Promise<void> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/auth/account`, { method: "DELETE" });
  },

  // ---- reviews ----
  addReview(
    slug: string,
    body: { score: number; tier: Tier; verdict: string; wouldReturn: boolean }
  ): Promise<Review> {
    if (!apiStatus.configured) return backendUnavailable();
    return http<Review>(`/spots/${slug}/reviews`, {
      method: "POST",
      body: JSON.stringify(body),
    });
  },

  saveSpot(slug: string): Promise<{ saved: boolean }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/spots/${slug}/save`, { method: "POST" });
  },

  unsaveSpot(slug: string): Promise<{ saved: boolean }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/spots/${slug}/save`, { method: "DELETE" });
  },

  lockers(): Promise<{ lockers: LockerSummary[] }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/lockers`);
  },

  locker(id: string): Promise<{ locker: LockerDetail }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/lockers/${id}`);
  },

  createLocker(body: { name: string; description?: string | null }): Promise<{ locker: LockerSummary }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/lockers`, {
      method: "POST",
      body: JSON.stringify(body),
    });
  },

  updateLocker(id: string, body: { name: string; description?: string | null }): Promise<{ locker: LockerSummary }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/lockers/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    });
  },

  deleteLocker(id: string): Promise<void> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/lockers/${id}`, { method: "DELETE" });
  },

  saveToLockers(slug: string, body: SaveToLockersBody): Promise<{ saved: boolean; lockerIds: string[] }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/spots/${slug}/save-to-lockers`, {
      method: "POST",
      body: JSON.stringify(body),
    });
  },

  removeFromLocker(lockerId: string, slug: string): Promise<void> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/lockers/${lockerId}/spots/${slug}`, { method: "DELETE" });
  },

  visits(slug: string): Promise<{ visits: VisitEntry[] }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/spots/${slug}/visits`);
  },

  googleSearch(query: string, signal?: AbortSignal, openNow = false): Promise<{ places: GoogleListing[] }> {
    return http("/places?q=" + encodeURIComponent(query) + (openNow ? "&open=1" : ""), { signal: signal ?? responseDeadline(8000) });
  },
  googlePlace(id: string): Promise<{ place: GoogleListing }> {
    return http("/places?id=" + encodeURIComponent(id));
  },
  memories(id: string): Promise<{ photos: string[] }> {
    return http("/visits/" + encodeURIComponent(id) + "/memories");
  },

  stamp(clientKey: string, place: PassportPlace, body: VisitBody, photos: string[] = []): Promise<{ visit: VisitEntry }> {
    return http("/passport/visits", {
      method: "POST",
      body: JSON.stringify({ clientKey, place, photos, ...body }),
    });
  },

  allVisits(): Promise<{ visits: VisitEntry[] }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/visits`);
  },

  addVisit(slug: string, body: VisitBody): Promise<{ visit: VisitEntry }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/spots/${slug}/visits`, {
      method: "POST",
      body: JSON.stringify(body),
    });
  },

  updateVisit(id: string, body: VisitBody & { photos?: string[]; place?: PassportPlace }): Promise<{ visit: VisitEntry }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/visits/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    });
  },

  deleteVisit(id: string): Promise<void> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/visits/${id}`, { method: "DELETE" });
  },

  uploadPhoto(
    slug: string,
    body: { imageBase64: string; mimeType: "image/jpeg" | "image/png" | "image/webp"; caption?: string | null; visibility: "public" | "private" }
  ): Promise<{ photo: SpotPhoto }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/spots/${slug}/photos`, {
      method: "POST",
      body: JSON.stringify(body),
    });
  },

  updatePhoto(id: string, body: { caption?: string | null; visibility?: "public" | "private" }): Promise<{ photo: SpotPhoto }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/photos/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    });
  },

  deletePhoto(id: string): Promise<void> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/photos/${id}`, { method: "DELETE" });
  },

  reportContent(body: {
    targetType: "review" | "photo" | "spot";
    targetId: string;
    reason: "inappropriate" | "spam" | "misleading" | "copyright" | "other";
    details?: string | null;
  }): Promise<{ received: boolean }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/reports`, {
      method: "POST",
      body: JSON.stringify(body),
    });
  },

  blockUser(userId: string): Promise<{ blocked: boolean }> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/blocks/${userId}`, { method: "POST" });
  },

  unblockUser(userId: string): Promise<void> {
    if (!apiStatus.configured) return backendUnavailable();
    return http(`/blocks/${userId}`, { method: "DELETE" });
  },
};
