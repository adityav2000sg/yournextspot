import type { Prisma } from "@prisma/client";

/**
 * Verdicts revealed together: while you're tagged on a visit and haven't rated it, what the others thought stays
 * sealed, so yours is your own. It ends when you rate it or say it wasn't you, and after a week at the latest, or a
 * friend's visit would stay hidden for good.
 */
export const SEALED_MS = 7 * 86_400_000;

export const isSealed = (m: { status: string; createdAt: Date } | null | undefined, now = Date.now()) =>
  m?.status === "invited" && now - m.createdAt.getTime() < SEALED_MS;

/** For a visit query's NOT: the visits still sealed for this person. */
export const sealedFor = (viewerId: string): Prisma.VisitEntryWhereInput => ({
  outing: { is: { members: { some: { userId: viewerId, status: "invited", createdAt: { gt: new Date(Date.now() - SEALED_MS) } } } } },
});
