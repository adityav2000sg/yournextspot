import type { Prisma } from "@prisma/client";

/**
 * You're tagged on a visit and haven't rated it. What the others thought shows on the visit at once (Boss, 1 Jan 2027),
 * but no alert says it before you've said yours: whatever feeds an alert leaves these out, and the app is told which they
 * are. Apps up to 1.3.6 also hide them on the page. It ends when you rate it or say it wasn't you, and after a week.
 */
export const SEALED_MS = 7 * 86_400_000;

export const isSealed = (m: { status: string; createdAt: Date } | null | undefined, now = Date.now()) =>
  m?.status === "invited" && now - m.createdAt.getTime() < SEALED_MS;

/** For a visit query's NOT: the visits still sealed for this person. */
export const sealedFor = (viewerId: string): Prisma.VisitEntryWhereInput => ({
  outing: { is: { members: { some: { userId: viewerId, status: "invited", createdAt: { gt: new Date(Date.now() - SEALED_MS) } } } } },
});
