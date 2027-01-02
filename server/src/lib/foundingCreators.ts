import { FOR_GOOD } from "./appStore.js";
import { FOUNDING_CREATORS } from "../data/foundingCreators.js";

export type Grant = { code: string; until: string } | { username: string; until: string };
type Account = { founder?: boolean; username?: string | null; friendCode?: string | null; inviteCode?: string | null; editionUntil?: Date | null };

/**
 * Their First Edition: given from the app (User.editionUntil) or named in the list. Null for everyone else.
 * It has no number and no limit, and never should: it's for Chili's first people, not a ranking of them.
 * `byUsername`: tied to the username they had, so it must not change.
 */
export function foundingGrant(user: Account, list: Grant[] = FOUNDING_CREATORS): { until: Date; byUsername: boolean } | null {
  if (user.editionUntil) return { until: user.editionUntil, byUsername: false };
  const same = (a: string, b: string | null | undefined) => Boolean(b) && a.toLowerCase() === b!.toLowerCase();
  const g = list.find((x) => ("code" in x ? same(x.code, user.friendCode) || same(x.code, user.inviteCode) : same(x.username, user.username)));
  return g ? { until: new Date(`${g.until}T23:59:59Z`), byUsername: "username" in g } : null;
}

/** Chili's founder has Pro for good; for everyone else, their Pro end date if the gift runs longer than what they have, else null (nothing to change). */
export function giftedPro(user: Account & { proUntil?: Date | null }, now = Date.now(), list: Grant[] = FOUNDING_CREATORS): Date | null {
  const until = user.founder ? FOR_GOOD : foundingGrant(user, list)?.until;
  return until && until.getTime() > now && until.getTime() > (user.proUntil?.getTime() ?? 0) ? until : null;
}
