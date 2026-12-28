/** Pure helpers for crew links (routes/crews.ts, routes/pages.ts), so tests can load them without a database. */
export const CREW_LINK_MS = 30 * 86_400_000;
export const crewLinkExpires = (l: { createdAt: Date }) => new Date(l.createdAt.getTime() + CREW_LINK_MS);
export const crewLinkExpired = (l: { createdAt: Date }, now = Date.now()) => now >= crewLinkExpires(l).getTime();

/** A token from a link, or null when it can't be one. */
export const crewToken = (raw: unknown): string | null =>
  typeof raw === "string" && /^[A-Za-z0-9_-]{16}$/.test(raw) ? raw : null;

/**
 * The sender's own invite link with the crew on it. Apps before 1.3.6 don't know about crews: they ignore `c` and
 * make the two of you friends, as any invite does.
 */
export const crewUrl = (base: string, code: string, key: string, token: string) =>
  `${base}/invite/${encodeURIComponent(code)}?k=${key}&c=${token}`;
