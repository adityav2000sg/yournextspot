import { FOUNDING_CREATORS } from "../data/foundingCreators.js";

export type Grant = { code: string; until: string } | { username: string; until: string };
type Account = { username?: string | null; friendCode?: string | null; inviteCode?: string | null; editionNo?: number | null; editionUntil?: Date | null };

export const EDITION_SIZE = 50;

const listed = (user: Account, list: Grant[]) => {
  const same = (a: string, b: string | null | undefined) => Boolean(b) && a.toLowerCase() === b!.toLowerCase();
  return list.find((g) => ("code" in g ? same(g.code, user.friendCode) || same(g.code, user.inviteCode) : same(g.username, user.username))) ?? null;
};

/** Their First Edition: given from the app (User.editionNo) or named in the list. Null for everyone else. `byUsername`: tied to the username they had, so it must not change. */
export function foundingGrant(user: Account, list: Grant[] = FOUNDING_CREATORS): { until: Date; byUsername: boolean } | null {
  if (user.editionNo && user.editionUntil) return { until: user.editionUntil, byUsername: false };
  const g = listed(user, list);
  return g ? { until: new Date(`${g.until}T23:59:59Z`), byUsername: "username" in g } : null;
}

/** Their First Edition number, 1 to 50; null for everyone else. */
export function editionNumber(user: Account, list: Grant[] = FOUNDING_CREATORS): number | null {
  const g = listed(user, list);
  const n = user.editionNo ?? (g ? list.indexOf(g) + 1 : 0);
  return n >= 1 && n <= EDITION_SIZE ? n : null;
}
/** The first number nobody has, or null when all 50 are given. The list's people keep theirs. */
export function nextEdition(given: number[], list: Grant[] = FOUNDING_CREATORS): number | null {
  for (let n = list.length + 1; n <= EDITION_SIZE; n++) if (!given.includes(n)) return n;
  return null;
}
/** "01 of 50", as it's sent to the app. */
export const editionText = (n: number) => `${String(n).padStart(2, "0")} of ${EDITION_SIZE}`;

/** Their Pro end date if the gift runs longer than what they have, else null (nothing to change). */
export function giftedPro(user: Account & { proUntil?: Date | null }, now = Date.now(), list: Grant[] = FOUNDING_CREATORS): Date | null {
  const until = foundingGrant(user, list)?.until;
  return until && until.getTime() > now && until.getTime() > (user.proUntil?.getTime() ?? 0) ? until : null;
}
