import crypto from "node:crypto";
import { prisma } from "../prisma.js";
import { cityIn, placeNames } from "./linkReader.js";
import type { Lang } from "./pushText.js";

/**
 * Reels sent to @chili.app as a message, through Meta's own API (Instagram API with Instagram login).
 *
 * OFF until INSTAGRAM_INBOX=1 and all three secrets are set in Railway: INSTAGRAM_TOKEN, INSTAGRAM_APP_SECRET and
 * INSTAGRAM_VERIFY_TOKEN. None of them is ever logged or sent anywhere but Meta.
 *
 * Meta sends us EVERY message to @chili.app, including Chili's own conversations with creators and cafés. So: only a
 * Reel or a post, only from somebody who connected their Chili account, and only the place names in its title are kept.
 * Everyone and everything else is dropped without a trace and without an answer.
 */
const API = "https://graph.instagram.com";
const VERSION = "v25.0";

export const inbox = () => ({
  token: (process.env.INSTAGRAM_TOKEN ?? "").trim(),
  secret: (process.env.INSTAGRAM_APP_SECRET ?? "").trim(),
  verify: (process.env.INSTAGRAM_VERIFY_TOKEN ?? "").trim(),
  handle: (process.env.INSTAGRAM_HANDLE ?? "chili.app").trim().replace(/^@/, ""),
});
/** Meta's check of our address needs only the made-up password, so it can be done before the inbox is switched on. */
export const canVerify = () => Boolean(inbox().verify);
export const inboxOn = () => { const c = inbox(); return process.env.INSTAGRAM_INBOX === "1" && Boolean(c.token && c.secret && c.verify); };

const same = (a: string, b: string) => {
  const x = crypto.createHash("sha256").update(a).digest(), y = crypto.createHash("sha256").update(b).digest();
  return crypto.timingSafeEqual(x, y);
};
export const rightVerifyToken = (t: unknown) => canVerify() && typeof t === "string" && same(t, inbox().verify);

/** Only Meta knows the app secret, so only Meta can have signed this. */
export function signedByMeta(body: Buffer | undefined, header: string | undefined, secret = inbox().secret): boolean {
  if (!body || !secret || !header?.startsWith("sha256=")) return false;
  return same(header.slice(7).toLowerCase(), crypto.createHmac("sha256", secret).update(body).digest("hex"));
}

// ---------- What Meta sends ----------

export type Heard = { from: string; ref: string | null; reels: { id: string; title: string; link: string | null }[] };

const text = (x: unknown) => (typeof x === "string" ? x : "");
const obj = (x: unknown) => (x && typeof x === "object" ? x as Record<string, unknown> : {});
const list = (x: unknown) => (Array.isArray(x) ? x : []);

/** An address somebody could open again. What Meta sends for a video is a file that stops working, so that isn't kept. */
function postLink(raw: string): string | null {
  try {
    const u = new URL(raw);
    return u.protocol === "https:" && /^(www\.)?instagram\.com$/i.test(u.hostname) && /^\/(reel|reels|p|tv)\//.test(u.pathname) ? `https://www.instagram.com${u.pathname}`.slice(0, 300) : null;
  } catch { return null; }
}

/** The parts of a delivery that could matter. Words people wrote are never read. */
export function readDelivery(body: unknown): Heard[] {
  const out: Heard[] = [];
  if (obj(body).object !== "instagram") return out;
  for (const entry of list(obj(body).entry)) for (const raw of list(obj(entry).messaging)) {
    const e = obj(raw), m = obj(e.message), from = text(obj(e.sender).id);
    // Our own answers come back to us too.
    if (!/^\d{1,40}$/.test(from) || m.is_echo === true || m.is_self === true || m.is_deleted === true) continue;
    // Where the link's code is depends on whether they'd written to @chili.app before.
    const ref = [e.referral, m.referral, obj(e.postback).referral].map((r) => text(obj(r).ref)).find(Boolean) ?? null;
    const mid = text(m.mid);
    const reels = !mid || mid.length > 400 ? [] : list(m.attachments).map(obj)
      .filter((a) => ["ig_reel", "reel", "share", "ig_post", "post"].includes(text(a.type)))
      .slice(0, 5).map((a, i) => ({ id: i ? `${mid}#${i}` : mid, title: text(obj(a.payload).title).slice(0, 4000), link: postLink(text(obj(a.payload).url)) }));
    if (ref || reels.length) out.push({ from, ref, reels });
  }
  return out;
}

// ---------- Connecting, and keeping what's sent ----------

const REF_MS = 60 * 60_000;
export const REEL_KEEP_DAYS = 30;
/** Most Reels one person can have waiting. */
export const MOST_WAITING = 200;

/** Opens @chili.app's messages in Instagram. The code in it says whose Chili this is, for an hour. */
export async function connectLink(userId: string): Promise<string> {
  await prisma.instagramRef.deleteMany({ where: { OR: [{ userId }, { createdAt: { lt: new Date(Date.now() - REF_MS) } }] } });
  const token = crypto.randomBytes(18).toString("base64url");
  await prisma.instagramRef.create({ data: { token, userId } });
  return `https://ig.me/m/${inbox().handle}?ref=${token}`;
}

export const ANSWER: Record<"connected" | "saved", Record<Lang, string>> = {
  connected: {
    en: "You're connected. Send me any Reel or post about a place, and it'll be waiting in Chili.",
    es: "Ya estás dentro. Envíame cualquier Reel o publicación sobre un sitio y te estará esperando en Chili.",
    "pt-BR": "Tudo conectado. Mande qualquer Reel ou post sobre um lugar, e ele vai estar esperando no Chili.",
    "pt-PT": "Está tudo ligado. Envia-me qualquer Reel ou publicação sobre um sítio, e fica à tua espera no Chili.",
    pl: "Połączone. Wyślij mi dowolną rolkę lub post o jakimś miejscu, a będzie czekać w Chili.",
  },
  saved: {
    en: "Got it. Open Chili to pick the place.",
    es: "Lo tengo. Abre Chili para elegir el sitio.",
    "pt-BR": "Recebido. Abra o Chili para escolher o lugar.",
    "pt-PT": "Já cá está. Abre o Chili para escolher o sítio.",
    pl: "Mam. Otwórz Chili i wybierz miejsce.",
  },
};

type Say = (to: string, words: string) => Promise<void>;

/** One delivery, start to finish. Safe to run twice: Meta sends again for 36 hours when it isn't sure we heard. */
export async function takeIn(heard: Heard[], cities: string[], say: Say = answer) {
  for (const h of heard) {
    let fresh = false;
    if (h.ref) {
      const ref = await prisma.instagramRef.findUnique({ where: { token: h.ref.slice(0, 100) } });
      // Used once: a link passed on to somebody else connects nobody.
      const took = ref && ref.createdAt.getTime() > Date.now() - REF_MS && (await prisma.instagramRef.deleteMany({ where: { token: ref.token } })).count > 0;
      if (ref && took) {
        await prisma.instagramLink.upsert({ where: { igId: h.from }, create: { igId: h.from, userId: ref.userId }, update: { userId: ref.userId, createdAt: new Date() } });
        fresh = true;
      }
    }
    const link = await prisma.instagramLink.findUnique({
      where: { igId: h.from },
      include: { user: { select: { id: true, pushTokens: { where: { locale: { not: null } }, orderBy: { updatedAt: "desc" }, take: 1, select: { locale: true } } } } },
    });
    if (!link) continue;
    let kept = 0;
    const room = MOST_WAITING - await prisma.sentReel.count({ where: { userId: link.userId, doneAt: null } });
    for (const r of h.reels.slice(0, Math.max(0, room))) {
      kept += (await prisma.sentReel.createMany({ data: [{ id: r.id, userId: link.userId, names: placeNames(r.title), city: cityIn(r.title, cities), link: r.link }], skipDuplicates: true })).count;
    }
    const lang = (link.user.pushTokens[0]?.locale as Lang) ?? "en";
    if (kept || fresh) await say(h.from, ANSWER[kept ? "saved" : "connected"][lang] ?? ANSWER[kept ? "saved" : "connected"].en).catch((e) => console.warn("Instagram answer not sent:", (e as Error).message));
  }
}

/** What's done, or never dealt with, goes after a month. */
export async function pruneReels(now = new Date()) {
  const before = new Date(now.getTime() - REEL_KEEP_DAYS * 86_400_000);
  await prisma.sentReel.deleteMany({ where: { createdAt: { lt: before } } });
  await prisma.instagramRef.deleteMany({ where: { createdAt: { lt: new Date(now.getTime() - REF_MS) } } });
}

// ---------- Talking to Meta ----------

/** An error that names what Meta said and never the address, which can hold the token. */
async function meta(path: string, init: RequestInit = {}): Promise<Record<string, unknown>> {
  let res: Response;
  try { res = await fetch(`${API}${path}`, { ...init, signal: AbortSignal.timeout(10_000) }); } catch { throw new Error("Meta didn't answer"); }
  const body = obj(await res.json().catch(() => null));
  if (!res.ok) throw new Error(`Meta said ${res.status} (code ${String(obj(body.error).code ?? "none")})`);
  return body;
}

async function answer(to: string, words: string) {
  await meta(`/${VERSION}/me/messages`, {
    method: "POST", headers: { authorization: `Bearer ${await token()}`, "content-type": "application/json" },
    body: JSON.stringify({ recipient: { id: to }, message: { text: words } }),
  });
}

const key = () => crypto.createHash("sha256").update(`chili-instagram:${inbox().secret}`).digest();
export function seal(plain: string): string {
  const iv = crypto.randomBytes(12), c = crypto.createCipheriv("aes-256-gcm", key(), iv);
  const body = Buffer.concat([c.update(plain, "utf8"), c.final()]);
  return Buffer.concat([iv, c.getAuthTag(), body]).toString("base64");
}
export function unseal(sealed: string): string | null {
  try {
    const b = Buffer.from(sealed, "base64"), d = crypto.createDecipheriv("aes-256-gcm", key(), b.subarray(0, 12));
    d.setAuthTag(b.subarray(12, 28));
    return Buffer.concat([d.update(b.subarray(28)), d.final()]).toString("utf8");
  } catch { return null; }
}

const NAME = "instagram";
const fromHash = () => crypto.createHash("sha256").update(inbox().token).digest("hex");
/** The newest token: the one from Railway, or what it has been renewed to since. */
async function token(): Promise<string> {
  const k = await prisma.keptToken.findUnique({ where: { name: NAME } });
  return (k && k.fromHash === fromHash() && unseal(k.sealed)) || inbox().token;
}

/** Tokens last 60 days. Renewed every week, so a few bad weeks don't cut the inbox off. */
export async function renewToken(now = new Date()) {
  const k = await prisma.keptToken.findUnique({ where: { name: NAME } });
  const mine = k?.fromHash === fromHash() ? k : null;
  if (!mine) {
    // Meta won't renew one that's less than a day old: note it, and come back in a week.
    const row = { sealed: seal(inbox().token), fromHash: fromHash(), at: now };
    await prisma.keptToken.upsert({ where: { name: NAME }, create: { name: NAME, ...row }, update: row });
    return;
  }
  if (now.getTime() - mine.at.getTime() < 7 * 86_400_000) return;
  const got = await meta(`/refresh_access_token?${new URLSearchParams({ grant_type: "ig_refresh_token", access_token: await token() })}`);
  if (text(got.access_token)) await prisma.keptToken.update({ where: { name: NAME }, data: { sealed: seal(text(got.access_token)), at: now } });
}

/** As the server starts: asks Meta for @chili.app's messages, and keeps the token fresh. Does nothing while it's off. */
export function startInbox() {
  if (!inboxOn()) return;
  const daily = () => renewToken().catch((e) => console.error("Instagram token not renewed:", (e as Error).message));
  void (async () => {
    await daily();
    await meta(`/${VERSION}/me/subscribed_apps?subscribed_fields=messages,messaging_referral,messaging_postbacks`, { method: "POST", headers: { authorization: `Bearer ${await token()}` } });
    console.log("Instagram inbox: on.");
  })().catch((e) => console.error("Instagram inbox:", (e as Error).message));
  setInterval(() => { void daily(); void pruneReels().catch(() => {}); }, 86_400_000).unref();
}
