import { Router, type Request } from "express";
import type { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { foundingGrant } from "../lib/foundingCreators.js";
import { FOUNDING_CREATORS } from "../data/foundingCreators.js";
import { refreshPro } from "../lib/pro.js";

/**
 * First Edition, handed out by Chili's editors from the Growth screen, so nobody's name or code goes in the public
 * code. Mounted under /native.
 */
export const editionsRouter = Router();
const isAdmin = (req: Request) => env.adminEmails.includes(((req as Request & { auth: AuthPayload }).auth.email ?? "").toLowerCase());
const NO = { error: "Only Chili's editors can do this." };
const select = { id: true, displayName: true, username: true, friendCode: true, inviteCode: true, editionUntil: true, _count: { select: { visitEntries: true } } } as const;
type Row = Prisma.UserGetPayload<{ select: typeof select }>;
const shown = (u: Row) => ({
  id: u.id, name: u.displayName ?? "No name yet", username: u.username, spots: u._count.visitEntries,
  has: foundingGrant(u) !== null, canTakeBack: u.editionUntil !== null,
});

/** Who has one. */
editionsRouter.get("/admin/editions", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json(NO);
  const names = FOUNDING_CREATORS.flatMap((g) => ("username" in g ? [g.username] : []));
  const rows = await prisma.user.findMany({ where: { OR: [{ editionUntil: { not: null } }, { username: { in: names } }] }, select, orderBy: { displayName: "asc" } });
  res.set("Cache-Control", "private, no-store").json({ people: rows.map(shown) });
});

/** The account behind a friend code or @username, to look at before giving. POST, so a code never sits in a web address. */
editionsRouter.post("/admin/editions/find", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json(NO);
  const who = String(req.body?.who ?? "").trim().replace(/^@/, "").slice(0, 60);
  if (!who) return res.status(400).json({ error: "Type their friend code or username." });
  const same = { equals: who, mode: "insensitive" as const };
  // A code first: a username can be spelled like someone else's code.
  const u = await prisma.user.findFirst({ where: { OR: [{ friendCode: same }, { inviteCode: same }] }, select })
    ?? await prisma.user.findFirst({ where: { username: who.toLowerCase() }, select });
  if (!u) return res.status(404).json({ error: "Nobody has that code or username. Check it with them." });
  res.set("Cache-Control", "private, no-store").json({ person: shown(u) });
});

/** Give it: the card, every invite reward and Chili Pro for a year and a month (the card itself comes with 1.3.6). Giving it twice changes nothing. */
editionsRouter.post("/admin/editions/:id", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json(NO);
  const u = await prisma.user.findUnique({ where: { id: req.params.id }, select });
  if (!u) return res.status(404).json({ error: "That account is gone." });
  if (foundingGrant(u)) return res.json({ person: shown(u) });
  const editionUntil = new Date();
  editionUntil.setUTCMonth(editionUntil.getUTCMonth() + 13);
  const given = await prisma.user.update({ where: { id: u.id }, data: { editionUntil, giftSeenAt: null }, select });
  await refreshPro(u.id);
  res.json({ person: shown(given) });
});

/** Take it back, for the wrong person. Pro they pay for stays. */
editionsRouter.delete("/admin/editions/:id", requireAuth, async (req, res) => {
  if (!isAdmin(req)) return res.status(403).json(NO);
  const n = await prisma.user.updateMany({ where: { id: req.params.id, editionUntil: { not: null } }, data: { editionUntil: null } });
  if (n.count === 0) return res.status(404).json({ error: "They don't have one you can take back here." });
  await refreshPro(req.params.id);
  res.json({ ok: true });
});
