import crypto from "node:crypto";
import { Router, type Request, type Response } from "express";
import { z } from "zod";
import type { Prisma } from "@prisma/client";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { blockedIds } from "../lib/social.js";
import { firstNameOf } from "../lib/inviteLookup.js";
import { shares, type Bill } from "../lib/outings.js";
import { pushToUser } from "../lib/push.js";
import { firstOf, pushText, type Lang } from "../lib/pushText.js";
import { slidingWindow } from "../lib/rateLimit.js";
import { fewestPayments, isKey, nameKey, shareKey, showMoney, userKey, type Key } from "../lib/tab.js";
import { between, billsOf, type TabBill } from "../lib/tabData.js";
import { dropIfEmpty, friendIdsOf } from "./outings.js";
import { APP_STORE_ID, brandPage, esc, storeLink } from "./pages.js";

/**
 * The tab: what's left over from shared bills, added up per friend. Chili keeps the sums and never touches the money:
 * people pay each other however they like, and whoever paid the bill ticks it off. Someone who owes can say they've paid,
 * which stays a claim until the other one agrees. Mounted under /native; the friend's web page is /t/:token.
 */
export const tabRouter = Router();
export const tabPages = Router();

const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth.userId;
const key = z.string().max(64).refine(isKey);
const newBatch = () => crypto.randomBytes(9).toString("base64url");
const claims = slidingWindow(20, 24 * 3_600_000, "tab.claims");
const linkTries = slidingWindow(40, 24 * 3_600_000, "tab.links");
const pageMisses = slidingWindow(60, 3_600_000, "tab.pageMisses");
const pageClaims = slidingWindow(20, 3_600_000, "tab.pageClaims");
const LINK_MS = 90 * 86_400_000;
const WEEK_MS = 7 * 86_400_000;

type Total = { currency: string; country: string | null; cents: number; amount: number };
/** What's open between two people, one sum for each kind of money. */
function totalsOf(bills: TabBill[], a: Key, b: Key, said = false): Total[] {
  const by = new Map<string, Total>();
  for (const x of bills) for (const d of between(x, a, b)) {
    if (!d.cents || (said && !d.claimed)) continue;
    const t = by.get(x.pot) ?? { currency: x.currency, country: x.country, cents: 0, amount: 0 };
    t.cents += d.signed; t.amount = t.cents / 100; by.set(x.pot, t);
  }
  return [...by.values()].filter((t) => t.cents !== 0).sort((p, q) => Math.abs(q.cents) - Math.abs(p.cents));
}
/** The part of it somebody has said is paid, and nobody has agreed to. */
const saidOf = (bills: TabBill[], a: Key, b: Key) => totalsOf(bills, a, b, true);
const nameOf = (bills: TabBill[], k: Key) => k.startsWith("u:")
  ? bills.flatMap((b) => b.people).find((p) => userKey(p.id) === k)?.displayName ?? null
  : bills.flatMap((b) => b.names).find((n) => nameKey(n) === k) ?? k.slice(2);

/** One line for each bill: what's still to pay on it, or what's owed back. Apps tell the lines apart by their bill. */
function lines(b: TabBill, mine: Key, k: Key) {
  const ds = between(b, mine, k), back = ds.filter((d) => d.back && d.cents > 0);
  const share = ds.filter((d) => !d.back);
  // Taken off the split and paid back: there's no share left to show, only that.
  return back.length ? back : share.length ? share : ds;
}

function person(bills: TabBill[], mine: Key, k: Key) {
  const rows = bills.flatMap((b) => lines(b, mine, k).map((d) => ({ b, d })));
  const u = bills.flatMap((b) => b.people).find((p) => userKey(p.id) === k);
  return {
    key: k, userId: u?.id ?? null, name: nameOf(bills, k), avatarVersion: u?.avatarAt?.getTime() ?? null,
    totals: totalsOf(bills, mine, k),
    // Said they'd paid, and nobody's agreed yet.
    claimed: rows.some(({ d }) => d.claimed && d.cents > 0),
    settledAt: rows.every(({ d }) => d.cents === 0) ? rows.reduce<Date | null>((l, { d }) => (d.settledAt && (!l || d.settledAt > l) ? d.settledAt : l), null) : null,
    bills: rows.map(({ b, d }) => ({
      outingId: b.outingId, clientKey: b.clientKey, place: b.place, country: b.country, visitDate: b.visitDate, currency: b.currency,
      // What it was, whichever way it goes: + they owe you.
      amount: (d.payer === mine ? d.share : -d.share) / 100, left: d.signed / 100, youPaid: (d.payer === mine) !== Boolean(d.back), claimed: d.claimed && d.cents > 0, settled: d.cents === 0,
      // They paid too much (or you did), before the bill went down.
      ...(d.back ? { back: true } : {}),
    })),
  };
}

/** Everyone you've something with, most owed first; people you're square with stay on it. */
tabRouter.get("/tab", requireAuth, async (req, res) => {
  const id = me(req), mine = userKey(id);
  const [bills, blocked, user] = await Promise.all([billsOf(id), blockedIds(id), prisma.user.findUnique({ where: { id }, select: { tabFree: true } })]);
  const keys = new Set(bills.flatMap((b) => b.debts.flatMap((d) => (d.payer === mine ? [d.debtor] : d.debtor === mine ? [d.payer] : []))));
  const people = [...keys].filter((k) => !(k.startsWith("u:") && blocked.has(k.slice(2)))).map((k) => person(bills, mine, k));
  const tell = await tellable(id, people.flatMap((p) => (p.userId && p.totals.some((t) => t.cents > 0) && !p.claimed ? [p.userId] : [])), bills, blocked);
  const size = (p: (typeof people)[number]) => Math.max(0, ...p.totals.map((t) => Math.abs(t.cents)));
  people.sort((a, b) => size(b) - size(a) || (a.name ?? "").localeCompare(b.name ?? ""));
  res.json({ people: people.map((p) => ({ ...p, ...(p.userId && tell.has(p.userId) ? { tell: tell.get(p.userId) } : {}) })), free: await freeKey(id, user?.tabFree ?? null) });
  void sweep(id).catch((e) => console.warn("Tab not swept:", (e as Error).message));
});

/** What they owe you on the bills they can open themselves: their tab adds up to this, whatever yours says. */
const theySee = (bills: TabBill[], mine: Key, them: Key) => totalsOf(bills.filter((b) => b.sees.has(them)), mine, them).filter((t) => t.cents > 0);

/**
 * Who can be sent the tab inside Chili, and when that last happened. A friend with something to see on their own tab, and a
 * phone that gets alerts about it. Everyone else is sent the link, which always reaches them.
 */
async function tellable(id: string, ids: string[], bills: TabBill[], blocked: Set<string>): Promise<Map<string, { sentAt: Date | null }>> {
  const owing = ids.filter((x) => !blocked.has(x) && theySee(bills, userKey(id), userKey(x)).length);
  if (!owing.length) return new Map();
  const [friends, phones, mutes, sent] = await Promise.all([
    friendIdsOf(id),
    // `friendNewsSince`: 1.3.6 or later, which is when the app got a tab to open.
    prisma.pushToken.findMany({ where: { userId: { in: owing }, friends: true, friendNewsSince: { not: null }, NOT: { offKinds: { has: "tab" } } }, select: { userId: true } }),
    prisma.friendMute.findMany({ where: { mutedId: id, userId: { in: owing } }, select: { userId: true } }),
    prisma.tabSent.findMany({ where: { fromId: id, toId: { in: owing } } }),
  ]);
  const reach = new Set(phones.map((p) => p.userId)), no = new Set(mutes.map((m) => m.userId)), at = new Map(sent.map((s) => [s.toId, s.sentAt]));
  return new Map(owing.filter((x) => friends.has(x) && reach.has(x) && !no.has(x)).map((x) => {
    const last = at.get(x);
    return [x, { sentAt: last && Date.now() - last.getTime() < WEEK_MS ? last : null }];
  }));
}

/** "Send Priya the tab" to a friend on Chili: an alert that opens hers, once a week at most. `sentAt` is when it went, also if that was before. */
tabRouter.post("/tab/tell", requireAuth, async (req, res) => {
  const body = z.object({ with: key }).safeParse(req.body);
  if (!body.success || !body.data.with.startsWith("u:")) return res.status(400).json({ error: "Whose tab?" });
  const id = me(req), mine = userKey(id), them = body.data.with, toId = them.slice(2);
  const [bills, blocked] = await Promise.all([billsOf(id), blockedIds(id)]);
  const p = person(bills, mine, them);
  if (!p.totals.some((t) => t.cents > 0) || p.claimed) return res.status(404).json({ error: p.claimed ? "They say they've paid." : "You're all square." });
  const can = (await tellable(id, [toId], bills, blocked)).get(toId);
  if (!can) return res.status(409).json({ error: "Send them the link instead." });
  if (can.sentAt) return res.json({ sentAt: can.sentAt, sent: false });
  const sentAt = new Date(), pair = { fromId: id, toId };
  // Two taps, or two phones: one of them sends it.
  const again = await prisma.tabSent.updateMany({ where: { ...pair, sentAt: { lte: new Date(sentAt.getTime() - WEEK_MS) } }, data: { sentAt } });
  const first = again.count ? again : await prisma.tabSent.createMany({ data: [{ ...pair, sentAt }], skipDuplicates: true });
  if (!first.count) return res.json({ sentAt: (await prisma.tabSent.findUnique({ where: { fromId_toId: pair } }))?.sentAt ?? sentAt, sent: false });
  await prisma.activityNote.create({ data: { userId: toId, kind: "tab", byId: id } });
  res.json({ sentAt, sent: true });
  const from = await prisma.user.findUnique({ where: { id }, select: { displayName: true } });
  const amount = theySee(bills, mine, them).map((t) => showMoney(t.currency, t.cents, t.country)).join(", ");
  await pushToUser(toId, (l: Lang) => pushText.tabSent(firstOf(from?.displayName, l), amount, l), { thread: "tab", kind: "tab", collapseId: `tab-sent-${id}`, data: { tab: "1", with: id }, from: id });
});

/** A visit everyone deleted was only kept for its bill (stillOwed): it goes once that's settled. */
async function sweep(userId: string) {
  const rows = await prisma.outingMember.findMany({ where: { userId, status: "left", outing: { members: { none: { status: "joined" } } } }, select: { outingId: true }, take: 50 });
  await dropIfEmpty(rows.map((r) => r.outingId));
}

/** Their free tab, following a typed name that has since joined Chili. */
async function freeKey(ownerId: string, k: string | null): Promise<string | null> {
  if (!k?.startsWith("n:")) return k;
  const links = await prisma.outingGuest.findMany({ where: { invitedById: ownerId, claimedById: { not: null } }, select: { name: true, claimedById: true } });
  const by = links.find((l) => nameKey(l.name) === k)?.claimedById;
  return by ? userKey(by) : k;
}

/** The first friend's tab opened is free for good. Set once. */
tabRouter.post("/tab/free", requireAuth, async (req, res) => {
  const body = z.object({ with: key }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Whose tab?" });
  await prisma.user.updateMany({ where: { id: me(req), tabFree: null }, data: { tabFree: body.data.with } });
  const u = await prisma.user.findUnique({ where: { id: me(req) }, select: { tabFree: true } });
  res.json({ free: await freeKey(me(req), u?.tabFree ?? null) });
});

/** Joined, or said they were there: the people who see the bill. */
async function atTable(outingId: string, userId: string) {
  const m = await prisma.outingMember.findUnique({ where: { outingId_userId: { outingId, userId } }, include: { outing: true } });
  return m && (m.status === "joined" || (m.status === "invited" && m.acceptedAt)) ? m.outing : null;
}

/** Who paid the whole bill. Anyone at the table can say so, or put it right. */
tabRouter.put("/outings/:id/payer", requireAuth, async (req, res) => {
  const body = z.object({ who: key.nullish() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Who paid?" });
  const o = await atTable(String(req.params.id), me(req));
  if (!o?.bill) return res.status(404).json({ error: "There's no bill on that visit any more." });
  const who = body.data.who ?? null;
  if (who) {
    const members = await prisma.outingMember.findMany({ where: { outingId: o.id }, select: { userId: true } });
    const seats = new Set([...members.map((m) => userKey(m.userId)), ...shares(o.bill as unknown as Bill).map(shareKey), ...o.guests.map(nameKey)]);
    if (!seats.has(who)) return res.status(400).json({ error: "They weren't at the table." });
  }
  await prisma.outing.update({ where: { id: o.id }, data: { paidBy: who } });
  res.json({ ok: true });
});

type Hit = { bill: TabBill; debtor: Key; payer: Key; had: number; full: number; back?: true };
/** Ticks them off in one go. Whoever is owed says it's paid; whoever owes only says so. A paid one is never turned back into a claim. */
async function tick(userId: string, hits: Hit[], sure: (h: Hit) => boolean): Promise<string | null> {
  if (!hits.length) return null;
  const batch = newBatch();
  for (const h of hits) {
    const id = { outingId_debtor_payer: { outingId: h.bill.outingId, debtor: h.debtor, payer: h.payer } };
    const data = { cents: h.full, before: h.had || null, claimed: !sure(h), batch, byId: userId, createdAt: new Date() };
    await prisma.tabMark.upsert({ where: id, create: { ...id.outingId_debtor_payer, ...data }, update: data });
  }
  return batch;
}

/** Gone again, down to what had been agreed before it. */
async function takeBack(where: Prisma.TabMarkWhereInput): Promise<number> {
  const marks = await prisma.tabMark.findMany({ where });
  for (const m of marks) {
    const id = { outingId_debtor_payer: { outingId: m.outingId, debtor: m.debtor, payer: m.payer } };
    if (m.before) await prisma.tabMark.update({ where: id, data: { cents: m.before, before: null, claimed: false, batch: newBatch() } });
    else await prisma.tabMark.delete({ where: id });
  }
  return marks.length;
}

/** One person's share of one bill: the tick beside their name. */
tabRouter.put("/outings/:id/paid", requireAuth, async (req, res) => {
  const body = z.object({ who: key, paid: z.boolean() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Whose share?" });
  const id = me(req), mine = userKey(id);
  const bill = (await billsOf(id, [String(req.params.id)]))[0];
  const d = bill?.debts.find((x) => x.debtor === body.data.who && !x.back);
  if (!bill || !d) return res.status(404).json({ error: "That share isn't on the bill any more." });
  // Whoever paid the bill, or whoever owes it. When a name without Chili paid, there's nobody else to say so.
  if (d.payer !== mine && d.debtor !== mine && !d.payer.startsWith("n:")) return res.status(403).json({ error: "Only they can say that." });
  if (body.data.paid) await tick(id, d.cents ? [{ bill, debtor: d.debtor, payer: d.payer, had: d.had, full: d.full }] : [], (h) => h.payer === mine || h.payer.startsWith("n:"));
  else {
    // Whoever owes can take back what they said, not what the other one agreed.
    const names = bill.aliases(d.debtor);
    if (d.payer === mine || d.payer.startsWith("n:")) await prisma.tabMark.deleteMany({ where: { outingId: bill.outingId, OR: [{ debtor: { in: names } }, { payer: { in: names }, debtor: { in: bill.aliases(d.payer) } }] } });
    else await takeBack({ outingId: bill.outingId, debtor: { in: names }, claimed: true });
  }
  res.json({ ok: true });
  if (body.data.paid && d.debtor === mine && d.payer.startsWith("u:")) void tell(d.payer.slice(2), id, showMoney(bill.currency, d.cents, bill.country));
});

async function tell(toId: string, fromId: string | null, amount: string, name?: string) {
  if (!claims.take(`${fromId ?? name}>${toId}`)) return;
  const from = fromId ? (await prisma.user.findUnique({ where: { id: fromId }, select: { displayName: true } }))?.displayName : name;
  await pushToUser(toId, (l: Lang) => pushText.tabPaid(firstOf(from, l), amount, l),
    { thread: "tab", kind: "tab", collapseId: `tab-${fromId ?? "guest"}`, data: { tab: "1", ...(fromId ? { with: fromId } : {}) }, ...(fromId ? { from: fromId } : {}) }).catch(() => undefined);
}

const open = (bills: TabBill[], a: Key, b: Key, said = false): Hit[] => bills.flatMap((bill) => between(bill, a, b).filter((d) => d.cents > 0 && (!said || d.claimed)).map((d) => ({ bill, debtor: d.debtor, payer: d.payer, had: d.had, full: d.full, back: d.back })));

/**
 * "Arjun has paid": everything between the two of you. The one who's owed says it's done; the one who owes says they've paid.
 * `said`: "I got it", an answer to what they said they'd paid, so a bill from after that stays open.
 */
tabRouter.post("/tab/settle", requireAuth, async (req, res) => {
  const body = z.object({ with: key, said: z.boolean().optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Whose tab?" });
  const id = me(req), mine = userKey(id), them = body.data.with, said = body.data.said === true;
  const bills = await billsOf(id);
  const totals = said ? saidOf(bills, mine, them) : totalsOf(bills, mine, them), owe = totals.filter((t) => t.cents < 0);
  // You owe them anything: only they can say it arrived. Someone who isn't on Chili can't, so there your word does.
  // Nor can someone who can't open that bill, for what they paid on it and get back: they've come off the visit, or never said yes.
  const hits = open(bills, mine, them, said), alone = (h: Hit) => h.back === true && h.payer === them && !h.bill.sees.has(them);
  const sure = !owe.length || them.startsWith("n:") || hits.every((h) => h.payer === mine || alone(h));
  const batch = await tick(id, hits, (h) => sure || alone(h));
  res.json({ batch, claimed: !sure });
  if (!sure && batch) void tell(them.slice(2), id, owe.map((t) => showMoney(t.currency, -t.cents, t.country)).join(", "));
});

/** "Not yet": they said they'd paid and it hasn't come. What they said goes back to owed, on every bill or on one, and they hear. */
tabRouter.post("/tab/not-yet", requireAuth, async (req, res) => {
  const body = z.object({ with: key, outingId: z.string().min(1).max(40).optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Whose tab?" });
  const id = me(req), mine = userKey(id), them = body.data.with;
  const bills = await billsOf(id, body.data.outingId ? [body.data.outingId] : undefined);
  const owed = saidOf(bills, mine, them).filter((t) => t.cents > 0);
  // Only an answer to them: what you've said you've paid yourself stays said.
  let back = 0;
  for (const h of open(bills, mine, them, true)) {
    const a = { in: h.bill.aliases(h.debtor) }, b = { in: h.bill.aliases(h.payer) };
    back += await takeBack({ outingId: h.bill.outingId, debtor: a, payer: b, claimed: true, OR: [{ byId: null }, { byId: { not: id } }] });
  }
  res.json({ back });
  if (!back || !owed.length || !them.startsWith("u:") || !claims.take(`${id}>${them.slice(2)}`)) return;
  const from = await prisma.user.findUnique({ where: { id }, select: { displayName: true } });
  await pushToUser(them.slice(2), (l: Lang) => pushText.tabNotYet(firstOf(from?.displayName, l), owed.map((t) => showMoney(t.currency, t.cents, t.country)).join(", "), l),
    { thread: "tab", kind: "tab", collapseId: `tab-${id}`, data: { tab: "1", with: id }, from: id }).catch(() => undefined);
});

/** Undo, for the one who did it. */
tabRouter.post("/tab/undo", requireAuth, async (req, res) => {
  const body = z.object({ batch: z.string().min(6).max(20) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Nothing to undo." });
  res.json({ undone: await takeBack({ batch: body.data.batch, byId: me(req) }) });
});

/** Every bill from a trip, settled in as few payments as possible. Bills with nobody down as paying are only counted. */
tabRouter.post("/tab/trip", requireAuth, async (req, res) => {
  const body = z.object({ outingIds: z.array(z.string().min(1).max(40)).min(1).max(120), settle: z.boolean().optional() }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Which bills?" });
  const id = me(req);
  const bills = await billsOf(id, body.data.outingIds);
  let batch: string | null = null;
  if (body.data.settle) {
    // Payments between two people cover debts between others, so the whole trip is ticked off together.
    batch = await tick(id, bills.flatMap((bill) => bill.debts.filter((d) => d.cents > 0).map((d) => ({ bill, debtor: d.debtor, payer: d.payer, had: d.had, full: d.full }))), () => true);
  }
  const pots = new Map<string, TabBill[]>();
  if (!body.data.settle) for (const b of bills) pots.set(b.pot, [...(pots.get(b.pot) ?? []), b]);
  const who = (k: Key) => { const u = bills.flatMap((b) => b.people).find((p) => userKey(p.id) === k); return { key: k, userId: u?.id ?? null, name: nameOf(bills, k), avatarVersion: u?.avatarAt?.getTime() ?? null }; };
  res.json({
    bills: bills.length, batch,
    payments: [...pots.values()].flatMap((bs) => fewestPayments(bs.flatMap((b) => b.debts)).map((p) => ({ from: who(p.from), to: who(p.to), currency: bs[0].currency, country: bs[0].country, amount: p.cents / 100 }))),
  });
});

// ---------- The friend's page ----------

/** "Send Arjun the tab". The same link while it lasts, so sending it twice doesn't leave two. */
tabRouter.post("/tab/link", requireAuth, async (req, res) => {
  const body = z.object({ with: key }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Whose tab?" });
  const ownerId = me(req), person = body.data.with;
  const bills = await billsOf(ownerId);
  const name = nameOf(bills, person);
  if (!open(bills, userKey(ownerId), person).length || !name) return res.status(404).json({ error: "You're all square." });
  let link = await prisma.tabLink.findFirst({ where: { ownerId, person, createdAt: { gt: new Date(Date.now() - LINK_MS / 2) } }, orderBy: { createdAt: "desc" } });
  if (!link) {
    if (!linkTries.take(ownerId)) return res.status(429).json({ error: "That's a lot of links for one day." });
    link = await prisma.tabLink.create({ data: { token: crypto.randomBytes(12).toString("base64url"), ownerId, person, name } });
  }
  res.json({ url: `${env.publicWebBase}/t/${link.token}` });
});

async function openLink(raw: string, ip: string) {
  const link = /^[A-Za-z0-9_-]{16}$/.test(raw) && pageMisses.allowed(ip)
    ? await prisma.tabLink.findUnique({ where: { token: raw }, include: { owner: { select: { displayName: true } } } }).catch(() => null) : null;
  if (!link || Date.now() - link.createdAt.getTime() > LINK_MS) { pageMisses.hit(ip); return null; }
  let person = link.person;
  if (person.startsWith("n:")) person = (await freeKey(link.ownerId, person)) ?? person;
  return { link, person, owner: firstNameOf(link.owner.displayName) ?? "your friend", bills: await billsOf(link.ownerId) };
}

const STYLE = `<style>
  .sum{font-family:Bric,-apple-system,sans-serif;font-size:clamp(34px,11vw,52px);line-height:1.05;color:#F7EEE6;margin:18px 0 4px}
  .rows{margin:22px 0 28px;border-radius:20px;background:rgba(255,255,255,.07);box-shadow:inset 0 0 0 1px rgba(255,255,255,.12);padding:4px 18px}
  .row{display:flex;gap:12px;justify-content:space-between;align-items:baseline;padding:14px 0;border-top:1px solid rgba(255,255,255,.1);font-size:17px;color:#F7EEE6}
  .row:first-child{border-top:0} .row span{min-width:0;overflow-wrap:anywhere} .row small{display:block;font-size:14px;color:rgba(247,238,230,.72)} .row b{white-space:nowrap;font-variant-numeric:tabular-nums}
  button.btn{width:100%;border:0;font-family:inherit;cursor:pointer} button.btn:disabled{opacity:.6} .oops{color:#FFB08A;min-height:1.5em;margin:12px 0 0}
</style>`;
const day = (d: Date) => d.toLocaleDateString("en-GB", { day: "numeric", month: "long", timeZone: "UTC" });

tabPages.get("/t/:token", async (req, res: Response) => {
  const token = String(req.params.token), got = await openLink(token, req.ip || "unknown");
  res.set({ "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" }).type("html");
  if (!got) return res.status(404).send(brandPage("Chili", `<p class="kick">Chili</p><h1>This link has run out</h1><p>Ask whoever sent it for a new one.</p>`, `<meta name="robots" content="noindex">`));
  const { link, person: them, bills } = got;
  const mine = userKey(link.ownerId), who = esc(got.owner);
  const rows = bills.flatMap((b) => between(b, mine, them).filter((d) => d.cents > 0).map((d) => ({ b, d })));
  const totals = totalsOf(bills, mine, them);
  const owed = totals.filter((t) => t.cents > 0), other = totals.filter((t) => t.cents < 0);
  const say = (ts: Total[]) => ts.map((t) => esc(showMoney(t.currency, Math.abs(t.cents), t.country))).join(" and ");
  const said = rows.length > 0 && rows.every(({ d }) => d.claimed);
  const list = rows.length ? `<div class="rows">${rows.map(({ b, d }) => `<div class="row"><span>${esc((b.here.has(them) && b.place) || "A bill")}<small>${b.here.has(them) ? `${day(b.visitDate)}, ` : ""}${d.back ? (d.payer === mine ? `${who} paid too much` : "you paid too much") : d.payer === mine ? `${who} paid` : "you paid"}</small></span><b>${esc(showMoney(b.currency, d.signed, b.country))}</b></div>`).join("")}</div>` : "";
  const body = !totals.length ? `<h1>You and ${who} are all square</h1><p>Nothing left to pay.</p>`
    : `<h1>${owed.length ? "Your share comes to" : `${who} owes you`}</h1><div class="sum">${say(owed.length ? owed : other)}</div>${owed.length && other.length ? `<p>${who} owes you ${say(other)}.</p>` : ""}${list}
${owed.length ? said ? `<p role="status">You've said it's paid. ${who} will tick it off when it arrives.</p>`
      : `<p>Pay ${who} however you usually do. Chili only keeps the sums.</p><form id="f"><button class="btn ember" type="submit">I've paid ${who}</button><p class="oops" role="alert"></p></form>
<script>(function(){var f=document.getElementById("f"),b=f.querySelector("button"),o=f.querySelector(".oops");f.addEventListener("submit",function(e){e.preventDefault();b.disabled=true;o.textContent="";
fetch(location.pathname+"/paid",{method:"POST"}).then(function(r){if(!r.ok)throw 0;location.reload()}).catch(function(){b.disabled=false;o.textContent="That didn't go through. Try again."})})})()</script>` : ""}`;
  const meta = `<meta name="robots" content="noindex"><meta property="og:title" content="Your tab with ${who}"><meta property="og:description" content="What's left over from the last few bills."><meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`;
  res.send(brandPage(`Your tab with ${who}`, `${STYLE}<p class="kick">From ${who}</p>${body}${/android/i.test(req.get("user-agent") ?? "") ? "" : `
<a class="btn glass" href="${storeLink("tab")}">Keep these places in Chili</a>`}`, meta));
});

/** "I've paid", from the page: a claim, never a tick. */
tabPages.post("/t/:token/paid", async (req, res) => {
  const ip = req.ip || "unknown";
  res.set("Cache-Control", "no-store");
  if (!pageClaims.take(ip)) return res.status(429).json({ error: "Try again in an hour." });
  const got = await openLink(String(req.params.token), ip);
  if (!got) return res.status(404).json({ error: "This link has run out." });
  const { link, person: them, bills } = got, mine = userKey(link.ownerId);
  const owed = totalsOf(bills, mine, them).filter((t) => t.cents > 0);
  const left = open(bills, mine, them).filter((h) => !h.bill.debts.some((d) => d.debtor === h.debtor && d.payer === h.payer && d.claimed));
  if (!owed.length || !left.length) return res.json({ ok: true });
  await tick(link.ownerId, left, () => false);
  // Nobody can undo it as theirs: whoever opened the page isn't signed in.
  await prisma.tabLink.update({ where: { token: link.token }, data: { saidPaidAt: new Date() } });
  res.json({ ok: true });
  void tell(link.ownerId, null, owed.map((t) => showMoney(t.currency, t.cents, t.country)).join(", "), link.name);
});
