import { FOUNDING_CREATORS } from "../data/foundingCreators.js";

export type Grant = { username: string; until: string };

/** The grant for this username, or null. */
export function foundingGrant(username: string | null | undefined, list: Grant[] = FOUNDING_CREATORS): Grant | null {
  const u = username?.toLowerCase();
  return (u && list.find((g) => g.username.toLowerCase() === u)) || null;
}

/** Their Pro end date if the gift runs longer than what they have, else null (nothing to change). */
export function giftedPro(user: { username?: string | null; proUntil?: Date | null }, now = Date.now(), list: Grant[] = FOUNDING_CREATORS): Date | null {
  const g = foundingGrant(user.username, list);
  if (!g) return null;
  const until = new Date(`${g.until}T23:59:59Z`);
  return until.getTime() > now && until.getTime() > (user.proUntil?.getTime() ?? 0) ? until : null;
}
