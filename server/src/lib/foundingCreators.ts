import { FOUNDING_CREATORS } from "../data/foundingCreators.js";

export type Grant = { code: string; until: string } | { username: string; until: string };
type Account = { username?: string | null; friendCode?: string | null; inviteCode?: string | null };

/** The grant for this account, by either of its codes or its username, or null. */
export function foundingGrant(user: Account, list: Grant[] = FOUNDING_CREATORS): Grant | null {
  const same = (a: string, b: string | null | undefined) => Boolean(b) && a.toLowerCase() === b!.toLowerCase();
  return list.find((g) => ("code" in g ? same(g.code, user.friendCode) || same(g.code, user.inviteCode) : same(g.username, user.username))) ?? null;
}

/** Their Pro end date if the gift runs longer than what they have, else null (nothing to change). */
export function giftedPro(user: Account & { proUntil?: Date | null }, now = Date.now(), list: Grant[] = FOUNDING_CREATORS): Date | null {
  const g = foundingGrant(user, list);
  if (!g) return null;
  const until = new Date(`${g.until}T23:59:59Z`);
  return until.getTime() > now && until.getTime() > (user.proUntil?.getTime() ?? 0) ? until : null;
}
