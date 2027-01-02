import { NOT_REPORTED, noticesFor } from "../lib/moderation.js";
import { Router, type Request } from "express";
import { z } from "zod";
import crypto from "node:crypto";
import bcrypt from "bcryptjs";
import { createRemoteJWKSet, jwtVerify } from "jose";
import { Prisma, type VisitEntry } from "@prisma/client";
import { env, canEmailAnyone, hasEmail, hasR2 } from "../env.js";
import { isPro } from "../lib/appStore.js";
import { CARD_COLOURS } from "../lib/cardColours.js";
import { prisma } from "../prisma.js";
import { nextPulse } from "../lib/pulse.js";
import { isSealed, sealedFor } from "../lib/sealed.js";
import { creditTakes, ledCount as countLed, noteTakeSeen } from "../lib/ledTo.js";
import { requireAuth, revokeAllTokens, revokeSignIn, signToken, type AuthPayload } from "../lib/auth.js";
import { deleteCloudPhotos } from "./cloudPhotos.js";
import { downloadUrl, readRange } from "../lib/r2.js";
import { visitDishes } from "../lib/dishes.js";
import { exchangeCode, openToken, revokeToken, sealToken } from "../lib/appleRevoke.js";
import { listSchema, rankingsSchema, visitSchema } from "../lib/schemas.js";
import { deleteAccount } from "../lib/account.js";
import { canClean } from "../lib/cleanMedia.js";
import { mask, unmask } from "../lib/mask.js";
import { saveThree, threeBody } from "../lib/three.js";
import { acceptEveryone, asAccount, clearFollows, followerIds, followingIds, monthOf, type Closeness } from "../lib/follows.js";
import { befriend, blockedIds, friendsOfFriend, mutedIds, seesThroughFriend, oneAtATime } from "../lib/social.js";
import { notifyContactsJoined, watchContacts } from "../lib/contactsJoined.js";
import { markActive } from "../lib/growth.js";
import { socialCounts } from "./visitsSocial.js";
import { BLOCKED, isObjectionable } from "../lib/wordFilter.js";
import { sendOtpEmail, sendReportAlert } from "../lib/email.js";
import { tellEditorsOfReport } from "../lib/editors.js";
import { isRealEmail, placeholderEmail } from "../lib/placeholderEmail.js";
import { cityBreakdown, distinctPlaces, favouritePlaces, monthWindow, profileStats, safeTimeZone, thisMonthPlaces, visitPlace } from "../lib/friendStats.js";
import { archetypeFor, cardFor } from "../lib/archetypeData.js";
import { validTimeZone } from "../lib/archetype.js";
import { CODE_TRIES, codeStem, friendCodeFor } from "../lib/friendCodes.js";
import { slidingWindow, TOO_MANY } from "../lib/rateLimit.js";
import { DEMO_FRIEND_CODE } from "../lib/demoFriend.js";
import { validInviteKey, inviteKey } from "../lib/inviteKey.js";
import { MIN_SHARED, compareTaste, pickTwin, sharedPlaces, type TasteMatch } from "../lib/tasteTwin.js";
import { appVersionStatus, minAppVersion } from "../lib/appVersion.js";
import { fxTable } from "../lib/fx.js";
import { ALERT_GROUPS, hasPush, pushFollowEvent, pushFriendEvent, pushToUser, type AlertGroup } from "../lib/push.js";
import { firstOf, langFrom, pushText, type Lang } from "../lib/pushText.js";
import { ageData, ageField, keepAge, mayStart, TOO_YOUNG, TooYoung, type SaidAge } from "../lib/age.js";
import { REASONS, weight } from "../lib/reportReasons.js";
import { exportVisit, visitsCsv } from "../lib/export.js";
import { cleanInviteCode, findInviter, firstNameOf } from "../lib/inviteLookup.js";
import { nowFriends } from "../lib/waitingNames.js";
import { tellAdded } from "../lib/addedTo.js";
import { joinOuting, claimLink, claimedNames, keepName, leaveOuting, correctKind, spreadShared } from "./outings.js";
import { cleanUsername, usernameProblem } from "../lib/usernames.js";
import { usernameTaken } from "../lib/usernameRequests.js";
import { foundingGrant, giftedPro } from "../lib/foundingCreators.js";
import { invitedCountOf, invitedPeopleOf, creditInvite } from "../lib/invites.js";
import { sharedChanges } from "../lib/outings.js";
import { pickEdit } from "../lib/visitEdit.js";
import { placeNameOf, stirCrewChats } from "../lib/chats.js";

/**
 * API for the native SwiftUI app. Bearer-token auth (see lib/auth.ts).
 * Visit photos live in Cloudflare R2 (see cloudPhotos.ts), tied to the account.
 */
export const nativeRouter = Router();

const appleJwks = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"));
const googleJwks = createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));

function me(req: Request) {
  return (req as Request & { auth: AuthPayload }).auth;
}

function newInviteCode() {
  // 8 characters, no lookalikes (0/O, 1/I/L). Kept for links already sent; new links use the friend code.
  const alphabet = "23456789ABCDEFGHJKMNPQRSTUVWXYZ";
  const bytes = crypto.randomBytes(8);
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("");
}

export const emailHash = (email: string) => crypto.createHash("sha256").update(email.trim().toLowerCase()).digest("hex");

/** Turns whatever someone typed ("aditya 42", "Aditya-42", a whole link) into a code to look up. */
export function normaliseCode(raw: string) {
  const last = raw.trim().split("/").filter(Boolean).pop() ?? "";
  return last.toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 14);
}

/** Finds whoever owns a friend code or an older invite code. */
export function findByCode(code: string) {
  return prisma.user.findFirst({ where: { OR: [{ friendCode: code }, { inviteCode: code }] } });
}

async function ensureInviteCode(userId: string, rename = false) {
  let user = await prisma.user.findUniqueOrThrow({ where: { id: userId } });
  if (!user.inviteCode) {
    for (let i = 0; i < 5 && !user.inviteCode; i++) {
      try {
        user = await prisma.user.update({ where: { id: userId }, data: { inviteCode: newInviteCode() } });
      } catch (e) {
        if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
      }
    }
  }
  if (!user.emailHash && isRealEmail(user.email)) {
    user = await prisma.user.update({ where: { id: userId }, data: { emailHash: emailHash(user.email) } });
    void notifyContactsJoined(userId);
  }
  // Your code is yours for good, whatever you rename yourself to. The one exception: a placeholder CHILI code gets a
  // real one if you give your name on your first day, before links with it have gone round.
  const placeholder = /^CHILI\d+$/.test(user.friendCode ?? "") && Date.now() - user.createdAt.getTime() < 24 * 3600_000;
  const wantsNew = !user.friendCode || (rename && placeholder && !codeStem(user.displayName).startsWith("CHILI"));
  if (wantsNew) {
    const had = user.friendCode;
    for (let i = 0; i < CODE_TRIES; i++) {
      const friendCode = friendCodeFor(user.displayName, i);
      // Someone's older invite code could read the same, and a code must only ever lead to one person.
      if (await findByCode(friendCode)) continue;
      try {
        // Only if nothing else gave them one meanwhile (two requests at once on a first open).
        await prisma.user.updateMany({ where: { id: userId, friendCode: had }, data: { friendCode } });
        user = await prisma.user.findUniqueOrThrow({ where: { id: userId } });
        break;
      } catch (e) {
        if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002")) throw e;
      }
    }
  }
  return user;
}

/** The day the first version with those limits can be out. Whoever joined before it never meets them. */
const LIMITS_FROM = new Date("2027-01-05T00:00:00Z");

function serializeMe(user: {
  memberNo?: number; dietary?: string[];
  id: string; email: string; displayName: string | null; inviteCode: string | null; friendCode?: string | null; shareVisits: boolean; publicList?: boolean;
  leaderboards?: boolean; publicProfile?: boolean; founder?: boolean; username?: string | null; usernameLockedAt?: Date | null; proUntil?: Date | null; editionUntil?: Date | null; giftSeenAt?: Date | null; tripCountry?: string | null; tripChanges?: number; cardFinish?: string | null; account?: string | null; tellMatches?: boolean | null;
  sharePhotos?: boolean; shareCompany?: boolean; shareSpend?: boolean; homeCity: string | null; avatarAt?: Date | null; createdAt: Date;
}) {
  return {
    id: user.id,
    email: isRealEmail(user.email) ? user.email : null,
    displayName: user.displayName,
    inviteCode: user.friendCode ?? user.inviteCode,
    // Signed, so whoever opens it can say yes and be friends at once (see /friends/invite). A typed code sends a request.
    inviteUrl: (user.friendCode ?? user.inviteCode) ? `${env.publicWebBase}/invite/${user.friendCode ?? user.inviteCode}?k=${inviteKey(user.id)}` : null,
    shareVisits: user.shareVisits,
    // What friends see when they open one of your visits, beyond the verdict, dishes and note.
    sharePhotos: user.sharePhotos ?? false,
    shareCompany: user.shareCompany ?? false,
    shareSpend: user.shareSpend ?? false,
    // Opt-in public page of their top 10 places (pages.ts /u/:code). The link only shows the list while this is on.
    publicList: user.publicList ?? false,
    publicListUrl: (user.friendCode ?? user.inviteCode) ? `${env.publicWebBase}/u/${user.friendCode ?? user.inviteCode}` : null,
    // On friends' leaderboards (counts only). Off: you still see the boards, friends don't see you on them.
    leaderboards: user.leaderboards ?? true,
    // Public: friends see your visit photos and your friend list. Private: neither, only your friend count.
    publicProfile: user.publicProfile ?? false,
    // "public" or "private", the Instagram way (lib/follows.ts). Null: not chosen, so friends only, as before.
    account: asAccount(user.account),
    // You and a friend hear when you both want to try a place, if you both said yes. Null: ask once.
    tellMatches: user.tellMatches ?? null,
    // An app can't tell null from an older server that says nothing, so this says the setting is here.
    asksMatches: true,
    follows: env.follows,
    // Setup ends with sending your three places to friends (lib/three.ts).
    shareThree: env.shareThree,
    phoneVerified: Boolean((user as { phoneHash?: string | null }).phoneHash),
    homeCity: user.homeCity,
    avatarVersion: user.avatarAt ? user.avatarAt.getTime() : null,
    memberSince: user.createdAt,
    // Founding-member number for the Chili card ("No. 0142").
    memberNo: user.memberNo ?? null,
    // Chili's founder, and founding creators (data/foundingCreators.ts): every invite reward (Founding stamp, colours,
    // Scoville) is theirs. No. 0001 stays with the founder alone.
    founder: (user.founder ?? false) || Boolean(foundingGrant(user)?.byUsername),
    // Given in the app (routes/editions.ts), First Edition is `edition` alone: 1.3.5 and older would turn `founder` into
    // the old red card and a "Founding stamp", so there it shows nothing until they update.
    // Set for the people with First Edition, else null. Never a number.
    edition: foundingGrant(user) ? "First Edition" : null,
    // Their First Edition and the free Pro with it are still to be opened: the app plays that once (1.3.6+).
    gift: isPro(user) && foundingGrant(user) !== null && !user.giftSeenAt,
    // @name for people search. Null until picked.
    username: user.username ?? null,
    // Confirmed on the "yours for good" screen: can't change any more.
    usernameLocked: Boolean(user.usernameLockedAt),
    // Chili Pro, and the card finish picked with it (kept, but not worn, once Pro ends).
    pro: isPro(user),
    // How often to ask as the app opens (PRO_ASK_EVERY in Railway): 1 every opening, N every Nth, 0 never.
    proAskEvery: env.proAskEvery,
    // Photos from places' own websites. Off unless SITE_PHOTOS=1 in Railway.
    sitePhotos: env.sitePhotos,
    sitePhotosNotIn: env.sitePhotosNotIn,
    // The Pro card on Home, for people without Pro: whether it's there, and its words when they're not the app's own.
    proBanner: env.proBanner,
    // The country of their free trip (1.3.6+). Null until it's made.
    tripCountry: user.tripCountry ?? null,
    tripChanges: user.tripChanges ?? 0,
    // Here before free had limits (receipts, lists, filters, your past, Hot Takes): they keep it all as it was.
    early: user.createdAt < LIMITS_FROM,
    cardFinish: user.cardFinish ?? null,
    // Q6: what picks should respect (vegetarian, vegan, halal, kosher, no-pork, no-alcohol, gluten-free).
    dietary: user.dietary ?? [],
    // Editors can hand-pick venue cover photos for everyone (see placePhotos.ts).
    admin: env.adminEmails.includes(user.email.toLowerCase()),
    // Apps older than this show "Update Chili to keep going" (lib/appVersion.ts). Null: any version is fine.
    minVersion: minAppVersion(),
    // Whether the AI extras exist (What people are saying, Instagram picks, receipt backup). Off unless GEMINI_ON=1.
    ai: Boolean(env.geminiApiKey),
  };
}

/** Exchange rates per 1 USD, for the Money total across currencies. 503 when we have none yet. */
nativeRouter.get("/fx", requireAuth, async (_req, res) => {
  const t = await fxTable();
  if (!t) return res.status(503).json({ error: "Exchange rates aren't available right now." });
  res.set("Cache-Control", "private, max-age=3600").json(t);
});

/** What version must-update is asking for, for checking a deploy. No sign-in needed; nothing personal. */
nativeRouter.get("/app/version", (_req, res) => {
  res.set("Cache-Control", "no-store").json(appVersionStatus());
});

async function signInWith(provider: "apple" | "google", sub: string, email: string | undefined, name: string | undefined, age: SaidAge) {
  const subField = provider === "apple" ? "appleSub" : "googleSub";
  let user = await prisma.user.findFirst({ where: { [subField]: sub } });
  if (!user && email) {
    // Same email as an existing account (for example from the web app): link it.
    user = await prisma.user.findUnique({ where: { email: email.toLowerCase() } });
    if (user) user = await prisma.user.update({ where: { id: user.id }, data: { [subField]: sub } });
  }
  if (user) await keepAge(user.id, age);
  else mayStart(age);
  if (!user) {
    user = await prisma.user.create({
      data: {
        ...ageData(age),
        email: (email ?? placeholderEmail(`${provider}-${sub}`)).toLowerCase(),
        displayName: name?.trim() || email?.split("@")[0] || null,
        [subField]: sub,
      },
    });
  } else if (!user.displayName && name?.trim()) {
    user = await prisma.user.update({ where: { id: user.id }, data: { displayName: name.trim() } });
  }
  user = await ensureInviteCode(user.id);
  const token = signToken({ userId: user.id, email: user.email }, "180d");
  return { token, user: serializeMe(user) };
}

// ---------- Auth ----------

nativeRouter.post("/auth/apple", async (req, res) => {
  const body = z.object({
    identityToken: z.string().min(20),
    fullName: z.string().max(80).optional(),
    authorizationCode: z.string().min(10).max(2000).optional(),
    age: ageField,
  }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Missing Apple sign-in token." });
  try {
    const { payload } = await jwtVerify(body.data.identityToken, appleJwks, {
      issuer: "https://appleid.apple.com",
      audience: env.appleBundleIds,
    });
    if (!payload.sub) throw new Error("no sub");
    // Apple writes it as true or "true". An address it hasn't confirmed never opens an account that's already here.
    const sure = String(payload.email_verified ?? true) === "true";
    const email = sure && typeof payload.email === "string" ? payload.email : undefined;
    const result = await signInWith("apple", payload.sub, email, body.data.fullName, body.data.age);
    // Keep Apple's refresh token (encrypted) so Delete account can revoke it.
    const clientId = typeof payload.aud === "string" ? payload.aud : env.appleBundleIds[0];
    if (body.data.authorizationCode && clientId) {
      const refresh = await exchangeCode(body.data.authorizationCode, clientId);
      if (refresh) {
        await prisma.user.update({ where: { id: result.user.id }, data: { appleRefreshToken: sealToken(`${clientId}|${refresh}`) } });
      }
    }
    res.json(result);
  } catch (e) {
    if (e instanceof TooYoung) return res.status(403).json(TOO_YOUNG);
    res.status(401).json({ error: "Apple sign-in could not be verified. Try again." });
  }
});

nativeRouter.post("/auth/google", async (req, res) => {
  const body = z.object({ idToken: z.string().min(20), age: ageField }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Missing Google sign-in token." });
  if (env.googleClientIds.length === 0) return res.status(503).json({ error: "Google sign-in isn't switched on yet." });
  try {
    const { payload } = await jwtVerify(body.data.idToken, googleJwks, {
      issuer: ["https://accounts.google.com", "accounts.google.com"],
      audience: env.googleClientIds,
    });
    if (!payload.sub) throw new Error("no sub");
    const email = payload.email_verified ? (payload.email as string | undefined) : undefined;
    res.json(await signInWith("google", payload.sub, email, payload.name as string | undefined, body.data.age));
  } catch (e) {
    if (e instanceof TooYoung) return res.status(403).json(TOO_YOUNG);
    res.status(401).json({ error: "Google sign-in could not be verified. Try again." });
  }
});

/**
 * S4: link another sign-in to this account (Apple on iPhone, Google on Android), so the same person never ends up
 * with two accounts. Refused if that Apple or Google account already belongs to someone else with data; an empty
 * duplicate (no visits, lists or friends) is folded in by moving its sign-in here and deleting it.
 */
nativeRouter.post("/me/link", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = z.object({ provider: z.enum(["apple", "google"]), idToken: z.string().min(20) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Missing the sign-in to link." });
  let sub: string;
  try {
    if (body.data.provider === "apple") {
      const { payload } = await jwtVerify(body.data.idToken, appleJwks, { issuer: "https://appleid.apple.com", audience: env.appleBundleIds });
      sub = String(payload.sub ?? "");
    } else {
      if (env.googleClientIds.length === 0) return res.status(503).json({ error: "Google sign-in isn't switched on yet." });
      const { payload } = await jwtVerify(body.data.idToken, googleJwks, { issuer: ["https://accounts.google.com", "accounts.google.com"], audience: env.googleClientIds });
      sub = String(payload.sub ?? "");
    }
    if (!sub) throw new Error("no sub");
  } catch {
    return res.status(401).json({ error: "That sign-in couldn't be verified. Try again." });
  }
  const field = body.data.provider === "apple" ? "appleSub" : "googleSub";
  const other = await prisma.user.findFirst({ where: { [field]: sub } });
  if (other && other.id !== userId) {
    const [visits, lists, friends] = await Promise.all([
      prisma.visitEntry.count({ where: { userId: other.id } }),
      prisma.placeList.count({ where: { userId: other.id } }),
      prisma.friendship.count({ where: { OR: [{ requesterId: other.id }, { addresseeId: other.id }] } }),
    ]);
    if (visits + lists + friends > 0) {
      return res.status(409).json({ error: `That ${body.data.provider === "apple" ? "Apple" : "Google"} account already has its own Chili with spots in it. Sign in with it to see them, or delete that one first.` });
    }
    await deleteAccount(other.id);
  }
  // Keep the empty duplicate's Apple refresh token, so deleting this account later still revokes Apple's link.
  const keepToken = other && other.id !== userId && other.appleRefreshToken ? { appleRefreshToken: other.appleRefreshToken } : {};
  await prisma.user.update({ where: { id: userId }, data: { [field]: sub, ...keepToken } });
  res.json({ signIns: await signInsOf(userId) });
});

export async function signInsOf(userId: string): Promise<string[]> {
  const u = await prisma.user.findUnique({ where: { id: userId }, select: { appleSub: true, googleSub: true, email: true } });
  if (!u) return [];
  return [u.appleSub ? "apple" : null, u.googleSub ? "google" : null, isRealEmail(u.email) ? "email" : null].filter((x): x is string => !!x);
}

// ---------- Email code sign-in (Android, and anyone without Apple or Google) ----------
// A six-digit code by email. The account is found by email, so someone who signed in on iPhone with Google or
// with Apple (sharing their real email) lands in the same account. Codes are bcrypt-hashed and last 10 minutes.

const EMAIL_CODE_TTL_MS = 10 * 60 * 1000;
const emailCodeSends = slidingWindow(5, 60 * 60_000, "native.emailCodeSends");
const emailCodeSendsByIp = slidingWindow(20, 60 * 60_000, "native.emailCodeSendsByIp");
const emailCodeChecks = slidingWindow(8, 15 * 60_000, "native.emailCodeChecks");
const emailCodeChecksByIp = slidingWindow(30, 15 * 60_000, "native.emailCodeChecksByIp");
const emailField = z.string().trim().toLowerCase().email().max(200).refine(isRealEmail);

/** Google Play's reviewers need a way in that doesn't depend on a real inbox: one fixed address and code, set in Railway. */
function reviewLogin(email: string, code?: string) {
  const reviewEmail = (process.env.PLAY_REVIEW_EMAIL ?? "").trim().toLowerCase();
  const reviewCode = (process.env.PLAY_REVIEW_CODE ?? "").trim();
  if (!reviewEmail || !/^\d{6}$/.test(reviewCode) || email !== reviewEmail) return false;
  return code === undefined ? true : crypto.timingSafeEqual(Buffer.from(code.padEnd(6)), Buffer.from(reviewCode));
}

nativeRouter.post("/auth/email/start", async (req, res) => {
  const email = emailField.safeParse(req.body?.email);
  if (!email.success) return res.status(400).json({ error: "Enter a valid email." });
  if (reviewLogin(email.data)) return res.json({ sent: true });
  if (env.isProd && !canEmailAnyone) return res.status(503).json({ error: "Email sign-in is taking a break. Try Google instead." });
  const ip = req.ip || "unknown";
  if (!emailCodeSends.take(email.data) || !emailCodeSendsByIp.take(ip)) return res.status(429).json({ error: "Too many codes asked for. Try again in an hour." });
  const code = String(crypto.randomInt(100000, 1000000));
  await prisma.otpCode.updateMany({ where: { email: email.data, consumed: false }, data: { consumed: true } });
  await prisma.otpCode.create({ data: { email: email.data, codeHash: await bcrypt.hash(code, 10), expiresAt: new Date(Date.now() + EMAIL_CODE_TTL_MS) } });
  const { delivered } = await sendOtpEmail(email.data, code);
  if (!delivered && env.isProd) return res.status(502).json({ error: "We couldn't send the email. Try again in a moment." });
  res.json({ sent: true, ...(!env.isProd && !hasEmail ? { devCode: code } : {}) });
});

nativeRouter.post("/auth/email/verify", async (req, res) => {
  const email = emailField.safeParse(req.body?.email);
  const code = z.string().trim().regex(/^\d{6}$/).safeParse(req.body?.code);
  if (!email.success || !code.success) return res.status(400).json({ error: "Enter the 6-digit code from the email." });
  const ip = req.ip || "unknown";
  if (!emailCodeChecks.take(email.data) || !emailCodeChecksByIp.take(ip)) return res.status(429).json({ error: "Too many tries. Ask for a new code in a few minutes." });
  if (!reviewLogin(email.data, code.data)) {
    const record = await prisma.otpCode.findFirst({
      where: { email: email.data, consumed: false, expiresAt: { gt: new Date() } },
      orderBy: { createdAt: "desc" },
    });
    if (!record) return res.status(400).json({ error: "That code has expired. Ask for a new one." });
    if (!(await bcrypt.compare(code.data, record.codeHash))) return res.status(400).json({ error: "That code isn't right. Check the email and try again." });
    await prisma.otpCode.update({ where: { id: record.id }, data: { consumed: true } });
  }
  let user = await prisma.user.findUnique({ where: { email: email.data } });
  const age = ageField.parse(req.body?.age);
  if (user) await keepAge(user.id, age);
  else if (age?.over16 === false) return res.status(403).json(TOO_YOUNG);
  else user = await prisma.user.create({ data: { ...ageData(age), email: email.data, displayName: null } });
  user = await ensureInviteCode(user.id);
  const token = signToken({ userId: user.id, email: user.email }, "180d");
  res.json({ token, user: serializeMe(user) });
});

// Development and automated tests only. Never enabled in production.
nativeRouter.post("/auth/dev", async (req, res) => {
  if (env.isProd) return res.status(404).end();
  const name = z.string().min(1).max(40).safeParse(req.body?.name);
  if (!name.success) return res.status(400).json({ error: "name required" });
  try { res.json(await signInWith("apple", `dev-${name.data.toLowerCase()}`, undefined, name.data, ageField.parse(req.body?.age))); }
  catch (e) { if (e instanceof TooYoung) return res.status(403).json(TOO_YOUNG); throw e; }
});

// ---------- Profile ----------

// The app calls this on every launch. A sign-in more than a week old gets a fresh 180-day token back, so someone
// who keeps using Chili is never signed out by the clock (older apps ignore the extra field).
const RENEW_AFTER_S = 7 * 24 * 3600;
export const DIETARY = ["vegetarian", "vegan", "halal", "kosher", "no-pork", "no-alcohol", "gluten-free"] as const;

nativeRouter.get("/me", requireAuth, async (req, res) => {
  const user = await prisma.user.findUnique({ where: { id: me(req).userId } });
  if (!user) return res.status(401).json({ error: "Account not found." });
  const iat = (req as typeof req & { auth?: { iat?: number } }).auth?.iat;
  const stale = typeof iat !== "number" || Date.now() / 1000 - iat > RENEW_AFTER_S;
  const token = stale ? signToken({ userId: user.id, email: user.email }, "180d") : undefined;
  markActive(user.id);
  // A founding creator's year of Pro. Saved on the account, so their card finish and Wallet card have it too.
  const gift = giftedPro(user);
  if (gift) await prisma.user.update({ where: { id: user.id }, data: { proUntil: gift } }).catch((e) => console.error("founding Pro failed", e));
  // People who joined through this person's links (invite, guest link, list, Hot Takes...): the invite ladder.
  // Only a count, so if it fails the rest of the profile still loads (the app keeps the count it had).
  const invitedCount = await invitedCountOf(user.id).catch((e) => { console.error("invitedCount failed", e); return undefined; });
  // Friends who loved somewhere because of this person (GET /because-of-you has the list).
  const ledCount = await countLed(user.id).catch((e) => { console.error("ledCount failed", e); return undefined; });
  // Followers and following, with friends in both. Same rule: a failure keeps the numbers the app had.
  const people = await Promise.all([followerIds(user.id), followingIds(user.id)])
    .then(([a, b]) => ({ followerCount: a.length, followingCount: b.length })).catch((e) => { console.error("follow counts failed", e); return {}; });
  res.json({ user: { ...serializeMe(await ensureInviteCode(user.id)), ...people, invitedCount, ledCount, signIns: await signInsOf(user.id), notices: await noticesFor(user.id).catch(() => []) }, ...(token ? { token } : {}) });
});

const accountTries = slidingWindow(10, 24 * 3_600_000, "native.accountTries"); // switching public and private

nativeRouter.patch("/me", requireAuth, async (req, res) => {
  const body = z.object({
    displayName: z.string().trim().min(1).max(40).optional(),
    shareVisits: z.boolean().optional(),
    publicList: z.boolean().optional(),
    sharePhotos: z.boolean().optional(),
    shareCompany: z.boolean().optional(),
    shareSpend: z.boolean().optional(),
    leaderboards: z.boolean().optional(),
    publicProfile: z.boolean().optional(),
    // Apps with following: chosen on a screen that says who will see what.
    account: z.enum(["public", "private"]).optional(),
    tellMatches: z.boolean().optional(),
    homeCity: z.string().trim().max(80).nullable().optional(),
    dietary: z.array(z.enum(DIETARY)).max(DIETARY.length).optional(),
    username: z.string().trim().max(40).optional(),
    // 1.3.6+: sent from the "yours for good" confirm. Locks the username for good.
    confirmUsername: z.boolean().optional(),
    // 1.3.6+: they opened their First Edition.
    giftSeen: z.literal(true).optional(),
    // "type": someone with First Edition who'd rather wear their eating type's own card. Free, like that card is.
    cardFinish: z.string().refine((k) => k === "type" || Object.hasOwn(CARD_COLOURS, k)).nullable().optional(),
  }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check your profile details." });
  if (body.data.cardFinish && body.data.cardFinish !== "type") {
    const cur = await prisma.user.findUnique({ where: { id: me(req).userId }, select: { proUntil: true } });
    if (!cur || !isPro(cur)) return res.status(402).json({ error: "That finish comes with Chili Pro.", code: "pro" });
  }
  if (body.data.username !== undefined) {
    const why = usernameProblem(body.data.username);
    if (why) return res.status(400).json({ error: why });
    body.data.username = cleanUsername(body.data.username);
    // Set once, for good (Boss, 18 Dec), counted from the confirm screen: 1.3.5 saved without one, so those can still change.
    const cur = await prisma.user.findUnique({ where: { id: me(req).userId }, select: { username: true, usernameLockedAt: true } });
    if (cur?.usernameLockedAt && cur.username !== body.data.username) return res.status(409).json({ error: "Your username is set for good.", code: "usernameLocked" });
    if (cur?.username === body.data.username) delete body.data.username;
    if (body.data.username && (await usernameTaken(body.data.username, me(req).userId))) return res.status(409).json({ error: "That username is taken. Try another." });
  }
  const { confirmUsername, giftSeen, ...fields } = body.data;
  const data: typeof fields & { usernameLockedAt?: Date; giftSeenAt?: Date } = fields.dietary ? { ...fields, dietary: [...new Set(fields.dietary)] } : { ...fields };
  if (confirmUsername && (data.username || (await prisma.user.findUnique({ where: { id: me(req).userId }, select: { username: true } }))?.username)) data.usernameLockedAt = new Date();
  if (giftSeen) data.giftSeenAt = new Date();
  // Public/private sets photos too. An older app's photo switch changes photos only, never the friend list.
  if (data.publicProfile !== undefined) data.sharePhotos = data.publicProfile;
  // An older app on another phone says Private: a public account closes too. Its Public only ever meant friends.
  if (data.publicProfile === false && !data.account) {
    await prisma.user.updateMany({ where: { id: me(req).userId, account: "public" }, data: { account: "private" } });
  }
  if (data.account) {
    const cur = await prisma.user.findUnique({ where: { id: me(req).userId }, select: { account: true } });
    if (cur?.account !== data.account) {
      // Closing an account always works, however often it was opened today. Only going public counts.
      if (data.account === "public" && !accountTries.take(me(req).userId)) return res.status(429).json(TOO_MANY);
      // Whoever may see your visits sees the photos on them and your lists of people, as on Instagram.
      data.publicProfile = true;
      data.sharePhotos = true;
      if (data.account === "public") data.shareVisits = true;
    }
  }
  let user;
  try {
    // A new name only goes on while it's still unlocked, so two phones confirming at once can't both win.
    user = await prisma.user.update({ where: { id: me(req).userId, ...(data.username ? { usernameLockedAt: null } : {}) }, data });
  } catch (e) {
    if (data.username && e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2025") return res.status(409).json({ error: "Your username is set for good.", code: "usernameLocked" });
    if (isDuplicate(e)) return res.status(409).json({ error: "That username is taken. Try another." });
    throw e;
  }
  if (data.account === "public") {
    for (const id of await acceptEveryone(user.id)) void pushFollowEvent(id, user.id, "followYes");
  }
  // A newcomer who just told us their name can now be announced to friends who have them in their contacts.
  if (body.data.displayName) void notifyContactsJoined(user.id);
  res.json({ user: serializeMe(body.data.displayName ? await ensureInviteCode(user.id, true) : user) });
});

/** The free trip was made, to this country. The first one counts for good; saying it again changes nothing.
 *  `changes` is how often it has been changed without Pro. It only goes up, so a new phone or a deleted trip doesn't start again. */
nativeRouter.post("/me/trip-country", requireAuth, async (req, res) => {
  const parsed = z.object({ country: z.string().regex(/^[A-Za-z]{2}$/), changes: z.number().int().min(0).max(1000).optional() }).safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: "Which country?" });
  await prisma.user.updateMany({ where: { id: me(req).userId, tripCountry: null }, data: { tripCountry: parsed.data.country.toUpperCase() } });
  const changes = parsed.data.changes ?? 0;
  if (changes) await prisma.user.updateMany({ where: { id: me(req).userId, tripChanges: { lt: changes } }, data: { tripChanges: changes } });
  const u = await prisma.user.findUnique({ where: { id: me(req).userId }, select: { tripCountry: true, tripChanges: true } });
  res.json({ tripCountry: u?.tripCountry ?? null, tripChanges: u?.tripChanges ?? 0 });
});

// ---------- Profile photo ----------
// A square JPEG the phone has already shrunk (about 400 px). Only you and your friends can load it.

const MAX_AVATAR = 300_000;

nativeRouter.put("/me/avatar", requireAuth, async (req, res) => {
  const b64 = z.string().min(100).max(MAX_AVATAR * 2).safeParse(req.body?.jpeg);
  if (!b64.success) return res.status(400).json({ error: "That photo is too big. Try another." });
  const data = Buffer.from(b64.data, "base64");
  if (data.length > MAX_AVATAR || data[0] !== 0xff || data[1] !== 0xd8) return res.status(400).json({ error: "That photo didn't come through. Try another." });
  const userId = me(req).userId;
  await prisma.avatar.upsert({ where: { userId }, create: { userId, data }, update: { data } });
  const user = await prisma.user.update({ where: { id: userId }, data: { avatarAt: new Date() } });
  res.json({ user: serializeMe(user) });
});

nativeRouter.delete("/me/avatar", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.avatar.deleteMany({ where: { userId } });
  const user = await prisma.user.update({ where: { id: userId }, data: { avatarAt: null } });
  res.json({ user: serializeMe(user) });
});

nativeRouter.get("/avatar/:userId", requireAuth, async (req, res) => {
  const viewer = me(req).userId;
  const owner = String(req.params.userId);
  if (owner !== viewer) {
    if ((await blockedIds(viewer)).has(owner)) return res.status(404).end();
    const friends = await prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: viewer, addresseeId: owner }, { requesterId: owner, addresseeId: viewer }] },
    });
    // Once someone has chosen public or private, their name and photo show to anyone on Chili, as on Instagram.
    const chosen = !friends && (await prisma.user.findFirst({ where: { id: owner, account: { not: null }, bannedAt: null }, select: { id: true } }));
    if (!friends && !chosen && !(await seesThroughFriend(viewer, owner))) return res.status(404).end();
  }
  const row = await prisma.avatar.findUnique({ where: { userId: owner } });
  if (!row) return res.status(404).end();
  res.set("Content-Type", "image/jpeg").set("Cache-Control", "private, max-age=86400").send(Buffer.from(row.data));
});

/** Permanently deletes the account and everything attached to it. */
nativeRouter.delete("/me", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Unlink Sign in with Apple first (App Store rule 5.1.1(v)). Best effort: deletion goes ahead regardless.
  const u = await prisma.user.findUnique({ where: { id: userId }, select: { appleRefreshToken: true } });
  if (u?.appleRefreshToken) {
    try {
      const [clientId, token] = openToken(u.appleRefreshToken).split("|");
      if (clientId && token) await revokeToken(token, clientId);
    } catch (e) {
      console.warn("Couldn't read the Apple token to revoke:", e);
    }
  }
  // Photos in R2 and on disk, then the account (cascades visits, lists, friendships, blocks). Reports about it stay.
  await deleteAccount(userId);
  res.status(204).end();
});

/**
 * This phone's Apple push address, for instant friend alerts. Another account signing in on the same phone takes it
 * over, so alerts follow whoever is signed in. `live` says whether the server pushes at all (an APNs key is set);
 * when it does, the phone stops saying the same things from its own background check.
 */
const pushTokenSchema = z.object({
  token: z.string().regex(/^[0-9a-fA-F]{32,200}$/),
  sandbox: z.boolean().optional(),
  friends: z.boolean().optional(),
  // 1.3.5+: the language the app is in, for translated pushes. Older apps read English alert titles, so they send none.
  locale: z.enum(["en", "es", "pt-BR", "pt-PT", "pl"]).optional(),
  // 1.3.5+: switches under Friends. Left out keeps what this phone had.
  kinds: z.object(Object.fromEntries(ALERT_GROUPS.map((g) => [g, z.boolean().optional()])) as Record<AlertGroup, z.ZodOptional<z.ZodBoolean>>).optional(),
  // 1.3.6+: this app leaves "Sara went to Kiln" to the server. Left out: it still makes them itself.
  friendNews: z.boolean().optional(),
});
nativeRouter.put("/me/push", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = pushTokenSchema.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "That isn't a push address." });
  const token = body.data.token.toLowerCase();
  const kinds = body.data.kinds;
  const data = {
    userId, sandbox: body.data.sandbox ?? false, friends: body.data.friends ?? true, locale: body.data.locale ?? null,
    ...(kinds ? { offKinds: ALERT_GROUPS.filter((g) => kinds[g] === false) } : {}),
  };
  const had = await prisma.pushToken.findUnique({ where: { token }, select: { userId: true, friendNewsSince: true } });
  // From the first time only, and afresh for someone else signing in: nothing from before is news.
  const friendNewsSince = !body.data.friendNews ? null : (had?.userId === userId && had.friendNewsSince) || new Date();
  await prisma.pushToken.upsert({ where: { token }, create: { token, ...data, friendNewsSince }, update: { ...data, friendNewsSince } });
  // Phones come and go: keep the ten most recent per person.
  const stale = await prisma.pushToken.findMany({ where: { userId }, orderBy: { updatedAt: "desc" }, skip: 10, select: { token: true } });
  if (stale.length) await prisma.pushToken.deleteMany({ where: { token: { in: stale.map((t) => t.token) } } });
  res.json({ live: hasPush });
});

/** Signing out: this phone stops getting this person's alerts. */
nativeRouter.delete("/me/push", requireAuth, async (req, res) => {
  const token = String(req.body?.token ?? req.query.token ?? "").toLowerCase();
  if (token) await prisma.pushToken.deleteMany({ where: { token, userId: me(req).userId } });
  res.status(204).end();
});

/**
 * Sign out on this phone: this sign-in stops working everywhere it might have been copied, and this phone stops
 * getting alerts (pass its push address as `pushToken`). Call before forgetting the token on the phone.
 */
nativeRouter.post("/auth/sign-out", requireAuth, async (req, res) => {
  const auth = me(req) as AuthPayload;
  const pushToken = String(req.body?.pushToken ?? "").toLowerCase();
  if (pushToken) await prisma.pushToken.deleteMany({ where: { token: pushToken, userId: auth.userId } });
  const cancelled = await revokeSignIn(auth);
  res.json({ cancelled });
});

/**
 * "Sign out everywhere" (a lost or stolen phone): every sign-in so far stops working, every phone stops getting
 * alerts, and this phone gets a fresh token back so it stays signed in. Send its push address again afterwards.
 */
nativeRouter.post("/auth/sign-out-everywhere", requireAuth, async (req, res) => {
  const { userId, email } = me(req);
  await revokeAllTokens(userId);
  await prisma.pushToken.deleteMany({ where: { userId } });
  res.json({ token: signToken({ userId, email }, "180d") });
});

// ---------- Visits ----------

export function serializeVisit(v: Prisma.VisitEntryGetPayload<object>) {
  return {
    id: v.id,
    clientKey: v.clientKey,
    place: visitPlace(v),
    visitDate: v.visitDate,
    verdict: v.verdict,
    rank: v.rank,
    moment: v.moment,
    vibes: v.vibes,
    answers: v.answers ?? {},
    withNames: v.withNames,
    note: v.note,
    outingId: v.outingId,
    justMe: v.justMe,
    // Settles two visits on one day at one meal, the same way on every phone.
    createdAt: v.createdAt,
    updatedAt: v.updatedAt,
  };
}

nativeRouter.get("/visits", requireAuth, async (req, res) => {
  const visits = await prisma.visitEntry.findMany({
    where: { userId: me(req).userId, verdict: { not: null } },
    orderBy: { visitDate: "desc" },
  });
  res.json({ visits: visits.map(serializeVisit) });
});

/** Idempotent: the app retries with the same clientKey after being offline. */
nativeRouter.put("/visits/:clientKey", requireAuth, async (req, res) => {
  const clientKey = z.string().min(6).max(80).safeParse(req.params.clientKey);
  const body = visitSchema.safeParse(req.body);
  if (!clientKey.success || !body.success) return res.status(400).json({ error: "Check the visit details." });
  const userId = me(req).userId;
  const { place, visitDate, placeOnly, changed, changedAnswers, baseNames, ...rest } = body.data;
  if (placeOnly) {
    const kept = await prisma.visitEntry.findUnique({ where: { userId_clientKey: { userId, clientKey: clientKey.data } } });
    if (!kept) return res.status(404).json({ error: "That visit isn't there any more." });
    const visit = await prisma.visitEntry.update({ where: { id: kept.id }, data: {
      customCategory: place.experience, customCuisine: place.cuisine ?? null, customArea: place.area ?? null, city: place.city ?? null, country: place.country ?? null,
    } });
    const o = visit.outingId ? await prisma.outing.findUnique({ where: { id: visit.outingId }, select: { creatorId: true, place: true } }) : null;
    if (o) await correctKind(visit, o);
    return res.json({ visit: serializeVisit(visit) });
  }
  const data = {
    visitDate,
    verdict: rest.verdict,
    rating: rest.verdict * 2,
    wouldReturn: rest.verdict >= 4,
    rank: rest.rank ?? null,
    moment: rest.moment ?? null,
    vibes: rest.vibes,
    answers: rest.answers,
    withNames: rest.withNames,
    note: rest.note ?? null,
    customName: place.name,
    customCategory: place.experience,
    customCuisine: place.cuisine ?? null,
    customArea: place.area ?? null,
    city: place.city ?? null,
    country: place.country ?? null,
    lat: place.lat ?? null,
    lng: place.lng ?? null,
    applePlaceId: place.applePlaceId ?? place.key,
    ...(rest.justMe !== undefined ? { justMe: rest.justMe } : {}),
  };
  const before = await prisma.visitEntry.findUnique({ where: { userId_clientKey: { userId, clientKey: clientKey.data } } });
  // A phone that hasn't heard yet that "Zed" opened their link and is Cleo.
  if (before?.outingId) data.withNames = await claimedNames(before.outingId, data.withNames);
  // Edited: only what was changed goes over what's here.
  const edit = changed && before ? pickEdit(data, before, { changed, changedAnswers, baseNames }) : data;
  let visit = await prisma.visitEntry.upsert({
    where: { userId_clientKey: { userId, clientKey: clientKey.data } },
    create: { userId, clientKey: clientKey.data, ...data, openTable: rest.openTable === true },
    update: rest.openTable ? { ...edit, openTable: true } : edit,
  });
  // Shared visits: an id joins (or links a visit you'd logged yourself), null leaves, left out keeps what it was.
  const was = before?.outingId ?? null;
  let added: string | null = null;
  // A "just me" visit can't be shared: it leaves the table it was at.
  const wants = visit.justMe ? null : rest.outingId === undefined || (changed && before && !changed.includes("outingId")) ? was : rest.outingId;
  if (was && wants !== was) await leaveOuting(userId, was);
  if (wants && wants !== was) {
    added = await joinOuting(userId, wants, visit);
    if (added) visit = await prisma.visitEntry.findUniqueOrThrow({ where: { id: visit.id } });
  } else if (wants && wants === was) {
    // Already in it: a change to the place, the day or the time of day reaches everyone's record.
    const o = await prisma.outing.findUnique({ where: { id: wants }, select: { creatorId: true, place: true, visitDate: true, moment: true } });
    const p = serializeVisit(visit).place;
    const what = o ? sharedChanges({ place: (o.place ?? {}) as { key?: string; name?: string; lat?: number | null; lng?: number | null }, visitDate: o.visitDate, moment: o.moment },
                                   { key: p.key, name: p.name ?? "", lat: p.lat, lng: p.lng, visitDate: visit.visitDate, moment: visit.moment }) : [];
    if (what.length) await spreadShared(userId, visit, what);
    if (o && !what.includes("place")) await correctKind(visit, o);
  }
  if (!wants && was) visit = await prisma.visitEntry.update({ where: { id: visit.id }, data: { outingId: null } });
  res.json({ visit: serializeVisit(visit) });
  if (added) void tellAdded(added, userId).catch((e) => console.warn("Added to a visit, not told:", (e as Error).message));
  void creditTakes(visit).catch((e) => console.warn("Because of you not noted:", (e as Error).message));
});

/**
 * The order of your ranking, whole, so a new phone gets it back exactly (a visit's `rank` is only where it stood the
 * day it was logged). `rankings: null` means it was never sent.
 */
nativeRouter.get("/rankings", requireAuth, async (req, res) => {
  const user = await prisma.user.findUnique({ where: { id: me(req).userId }, select: { rankings: true } });
  res.json({ rankings: user?.rankings ?? null });
});

nativeRouter.put("/rankings", requireAuth, async (req, res) => {
  const body = rankingsSchema.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check the ranking." });
  await prisma.user.update({ where: { id: me(req).userId }, data: { rankings: body.data.rankings } });
  res.json({ ok: true });
});

nativeRouter.delete("/visits/:clientKey", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  // Deleting yours never deletes theirs: in a shared visit you leave it, and the others keep their records.
  const shared = await prisma.visitEntry.findMany({ where: { userId, clientKey: req.params.clientKey, outingId: { not: null } }, select: { outingId: true } });
  await prisma.visitEntry.deleteMany({ where: { userId, clientKey: req.params.clientKey } });
  await deleteCloudPhotos({ userId, visitClientKey: req.params.clientKey });
  for (const s of shared) if (s.outingId) {
    await keepName(userId, s.outingId);
    await leaveOuting(userId, s.outingId);
  }
  res.status(204).end();
});

// ---------- Lists ----------

nativeRouter.get("/lists", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const blocked = await blockedIds(userId);
  const lists = await prisma.placeList.findMany({
    where: { OR: [{ userId }, { members: { some: { userId } } }] },
    orderBy: { createdAt: "asc" },
    include: {
      items: { orderBy: [{ position: "asc" }, { createdAt: "asc" }] },
      user: { select: { id: true, displayName: true, avatarAt: true } },
      members: { include: { user: { select: { id: true, displayName: true, avatarAt: true } } } },
    },
  });
  res.json({
    lists: lists.filter((l) => l.userId === userId || !blocked.has(l.userId)).map((l) => serializeList(l, userId)),
  });
});

type FullList = Prisma.PlaceListGetPayload<{ include: { items: true; user: { select: { id: true; displayName: true; avatarAt: true } }; members: { include: { user: { select: { id: true; displayName: true; avatarAt: true } } } } } }>;
export function serializeList(l: FullList, viewer: string) {
  return {
    listId: l.id,
    clientKey: l.clientKey, name: l.name, emoji: l.emoji,
    items: l.items.map((i) => ({ placeKey: i.placeKey, place: i.place })),
    role: l.userId === viewer ? "owner" : "editor",
    owner: person(l.user),
    collaborators: l.members.map((m) => person(m.user)),
    shared: l.shared,
    shareUrl: l.shared && l.shareToken ? `${env.publicWebBase}/l/${l.shareToken}` : null,
    version: l.updatedAt.getTime(),
  };
}

const listInclude = {
  items: { orderBy: [{ position: "asc" as const }, { createdAt: "asc" as const }] },
  user: { select: { id: true, displayName: true, avatarAt: true } },
  members: { include: { user: { select: { id: true, displayName: true, avatarAt: true } } } },
};
const listEditPush = slidingWindow(1, 3_600_000, "native.listEditPush");

async function writeItems(tx: Prisma.TransactionClient, listId: string, items: { placeKey: string; place: unknown }[]) {
  await tx.placeListItem.deleteMany({ where: { listId } });
  if (items.length) {
    await tx.placeListItem.createMany({
      data: items.map((i, position) => ({ listId, placeKey: i.placeKey, place: i.place as object, position })),
      skipDuplicates: true,
    });
  }
}

nativeRouter.put("/lists/:clientKey", requireAuth, async (req, res) => {
  const body = listSchema.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check the list details." });
  const userId = me(req).userId;
  const clientKey = req.params.clientKey.slice(0, 80);
  const before = await prisma.placeList.findUnique({ where: { userId_clientKey: { userId, clientKey } }, include: listInclude });
  if (before && (before.members.length || body.data.checkVersion) && body.data.baseVersion !== undefined && body.data.baseVersion !== before.updatedAt.getTime()) {
    return res.status(409).json({ error: before.members.length ? "Someone else changed this list. Here's the latest." : "You changed this list on another phone. Here's the latest.", list: serializeList(before, userId) });
  }
  const sharing = body.data.shared ?? before?.shared ?? false;
  if (sharing && isObjectionable(body.data.name)) return res.status(400).json(BLOCKED);
  // Collaborators: your friends only, nobody blocked.
  let collaborators: string[] | undefined;
  // Banned: who's on it stays as it was, out of sight, so nobody is dropped if the ban is lifted.
  if (body.data.collaboratorIds && !me(req).banned) {
    const blocked = await blockedIds(userId);
    const links = await prisma.friendship.findMany({
      where: { status: "accepted", OR: [{ requesterId: userId, addresseeId: { in: body.data.collaboratorIds } }, { addresseeId: userId, requesterId: { in: body.data.collaboratorIds } }] },
      select: { requesterId: true, addresseeId: true },
    });
    collaborators = links.map((x) => (x.requesterId === userId ? x.addresseeId : x.requesterId)).filter((id) => !blocked.has(id));
  }
  const list = await prisma.$transaction(async (tx) => {
    const l = await tx.placeList.upsert({
      where: { userId_clientKey: { userId, clientKey } },
      create: { userId, clientKey, name: body.data.name, emoji: body.data.emoji ?? null, shared: sharing, shareToken: sharing ? newShareToken() : null },
      update: {
        name: body.data.name, emoji: body.data.emoji ?? null,
        ...(body.data.shared !== undefined ? { shared: body.data.shared, ...(body.data.shared && !before?.shareToken ? { shareToken: newShareToken() } : {}) } : {}),
      },
    });
    await writeItems(tx, l.id, body.data.items);
    if (collaborators) {
      await tx.placeListMember.deleteMany({ where: { listId: l.id, userId: { notIn: collaborators } } });
      await tx.placeListMember.createMany({ data: collaborators.map((u) => ({ listId: l.id, userId: u })), skipDuplicates: true });
    }
    await tx.placeList.update({ where: { id: l.id }, data: { updatedAt: new Date() } });
    return tx.placeList.findUniqueOrThrow({ where: { id: l.id }, include: listInclude });
  });
  const added = (collaborators ?? []).filter((c) => !before?.members.some((m) => m.userId === c));
  if (added.length) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    for (const id of added) {
      void pushToUser(id, (l) => pushText.listInvite(firstOf(from?.displayName, l), list.name, l),
        { thread: "lists", kind: "list", collapseId: `list-${list.id}`, data: { listId: list.id }, from: userId });
    }
  }
  res.json(serializeList(list, userId));
});

/** R2: a collaborator (or the owner) edits the places on a shared list. */
nativeRouter.put("/lists/by-id/:id/items", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const body = listSchema.pick({ items: true, baseVersion: true }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Check the list details." });
  const l = await prisma.placeList.findUnique({ where: { id: req.params.id }, include: listInclude });
  if (!l || (l.userId !== userId && !l.members.some((m) => m.userId === userId))) return res.status(404).json({ error: "That list isn't shared with you any more." });
  if (body.data.baseVersion !== undefined && body.data.baseVersion !== l.updatedAt.getTime()) {
    return res.status(409).json({ error: "Someone else changed this list. Here's the latest.", list: serializeList(l, userId) });
  }
  const before = new Set(l.items.map((i) => i.placeKey));
  const list = await prisma.$transaction(async (tx) => {
    await writeItems(tx, l.id, body.data.items);
    await tx.placeList.update({ where: { id: l.id }, data: { updatedAt: new Date() } });
    return tx.placeList.findUniqueOrThrow({ where: { id: l.id }, include: listInclude });
  });
  const newOnes = body.data.items.filter((i) => !before.has(i.placeKey));
  if (newOnes.length) {
    const from = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true } });
    const name = (newOnes[0].place as { name?: string }).name ?? "a place";
    for (const id of [l.userId, ...l.members.map((m) => m.userId)]) {
      if (id === userId || !listEditPush.take(`${l.id}:${id}`)) continue;
      void pushToUser(id, (lang) => pushText.listAdded(firstOf(from?.displayName, lang), name, newOnes.length - 1, l.name, lang),
        { thread: "lists", kind: "list", collapseId: `list-${l.id}`, data: { listId: l.id }, from: userId });
    }
  }
  res.json(serializeList(list, userId));
});

/** A collaborator steps off a list. */
nativeRouter.post("/lists/by-id/:id/leave", requireAuth, async (req, res) => {
  await prisma.placeListMember.deleteMany({ where: { listId: req.params.id, userId: me(req).userId } });
  res.status(204).end();
});

/** G2: a shared list by its public token, for "Save all to Chili". No sign-in needed (the page is public anyway). */
nativeRouter.get("/lists/shared/:token", async (req, res) => {
  // Apps up to 1.3.6 (74) encode "-" and "_" twice, so they arrive as "%2D" and "%5F": read those as the characters they mean.
  const token = req.params.token.replace(/%2D/gi, "-").replace(/%5F/gi, "_").slice(0, 40);
  const l = await prisma.placeList.findUnique({
    where: { shareToken: token },
    include: { items: { orderBy: [{ position: "asc" }, { createdAt: "asc" }] }, user: { select: { id: true, displayName: true, avatarAt: true, bannedAt: true } } },
  });
  if (!l || !l.shared || l.user.bannedAt) return res.status(404).json({ error: "That list isn't shared any more." });
  res.set("Cache-Control", "public, max-age=60").json({
    name: l.name, owner: person(l.user), items: l.items.map((i) => ({ placeKey: i.placeKey, place: i.place })),
  });
});

const newShareToken = () => crypto.randomBytes(9).toString("base64url");

nativeRouter.delete("/lists/:clientKey", requireAuth, async (req, res) => {
  await prisma.placeList.deleteMany({ where: { userId: me(req).userId, clientKey: req.params.clientKey } });
  res.status(204).end();
});

// ---------- Friends ----------

/** A friend's taste match for their profile: the number only once there's enough to go on, with the reasons. */
function tasteSummary(m: TasteMatch) {
  return {
    shared: m.shared,
    agreement: m.shared >= MIN_SHARED ? m.agreement : null,
    bothLoved: m.bothLoved.slice(0, 5),
    splits: m.splits.slice(0, 3),
  };
}

export function person(u: { id: string; displayName: string | null; avatarAt?: Date | null; username?: string | null }) {
  return { id: u.id, name: u.displayName ?? "Friend", avatarVersion: u.avatarAt ? u.avatarAt.getTime() : null, ...(u.username ? { username: u.username } : {}) };
}

/**
 * Has anything about your people changed? The app asks this every few seconds while it's open, and fetches friends and
 * shared visits only when `stamp` is a new one, so they turn up by themselves with or without notifications. Covers
 * friendships and requests, who follows you or asks to, shared visits you're in, and friends' own visits. `every`: seconds until the next ask
 * (lib/pulse.ts).
 */
nativeRouter.get("/pulse", requireAuth, async (req, res) => {
  const id = me(req).userId;
  const [row] = await prisma.$queryRaw<{ stamp: string }[]>`
    WITH f AS (
      SELECT "requesterId" || "addresseeId" || status::text AS k, status::text AS status,
             CASE WHEN "requesterId" = ${id} THEN "addresseeId" ELSE "requesterId" END AS other
      FROM "Friendship" WHERE "requesterId" = ${id} OR "addresseeId" = ${id}
    ), o AS (SELECT "outingId" FROM "OutingMember" WHERE "userId" = ${id} AND status IN ('invited', 'joined'))
    SELECT md5(concat_ws('|',
      (SELECT string_agg(k, ',' ORDER BY k) FROM f),
      -- Your own yes isn't news to you: a beat for it reloads the page under the Follow back it just showed.
      (SELECT concat(count(*), '/', count(*) FILTER (WHERE status = 'pending' AND "followerId" = ${id}), '/', max("createdAt")) FROM "Follow" WHERE "followerId" = ${id} OR "followeeId" = ${id}),
      (SELECT count(*)::text || max(m."updatedAt")::text FROM "OutingMember" m JOIN o USING ("outingId")),
      (SELECT count(*)::text || max(x."updatedAt")::text FROM "Outing" x JOIN o ON o."outingId" = x.id),
      (SELECT count(*)::text || max(v."updatedAt")::text FROM "VisitEntry" v JOIN f ON f.other = v."userId" AND f.status = 'accepted' WHERE v.verdict IS NOT NULL AND NOT v."justMe")
    )) AS stamp`;
  res.set("Cache-Control", "private, no-store").json({ stamp: row.stamp, every: nextPulse(id, row.stamp) });
});

type SpotCounts = { spots: number; thisMonthSpots: number };
const counted = new Map<string, { version: string; counts: SpotCounts }>();
/**
 * How many places each of these people has been. Working it out reads every place they've logged, and an open app asks
 * often, so it's done again only for someone whose visits changed (or when the day turned).
 */
async function spotCounts(ids: string[], tz: string): Promise<Map<string, SpotCounts>> {
  const out = new Map<string, SpotCounts>();
  if (!ids.length) return out;
  const now = new Date(), day = now.toLocaleDateString("en-CA", { timeZone: tz });
  const where = { verdict: { not: null }, justMe: false };
  const versions = new Map((await prisma.visitEntry.groupBy({ by: ["userId"], where: { ...where, userId: { in: ids } }, _count: true, _max: { updatedAt: true } }))
    .map((v) => [v.userId, `${v._count}|${v._max.updatedAt?.getTime()}`]));
  const stale: string[] = [];
  for (const id of ids) {
    const version = `${versions.get(id) ?? ""}|${day}`, hit = counted.get(`${id}|${tz}`);
    if (hit?.version === version) out.set(id, hit.counts); else stale.push(id);
  }
  if (!stale.length) return out;
  // One row per (person, place): cheap however many visits they've logged.
  const places = await prisma.visitEntry.groupBy({ by: ["userId", "applePlaceId", "customName", "city", "customArea"], where: { ...where, userId: { in: stale } } });
  const recent = await prisma.visitEntry.findMany({
    where: { ...where, userId: { in: stale }, visitDate: monthWindow(now) },
    select: { userId: true, applePlaceId: true, customName: true, city: true, customArea: true, visitDate: true },
  });
  if (counted.size + stale.length > 50_000) counted.clear();
  for (const id of stale) {
    const counts = { spots: distinctPlaces(places.filter((p) => p.userId === id)), thisMonthSpots: thisMonthPlaces(recent.filter((v) => v.userId === id), now, tz) };
    out.set(id, counts);
    counted.set(`${id}|${tz}`, { version: `${versions.get(id) ?? ""}|${day}`, counts });
  }
  return out;
}

/**
 * Friends, and requests both ways. Friends who share their visits also come with `spots` (distinct places, all
 * time) and `thisMonthSpots` (distinct places this calendar month, in the zone given by ?tz=<IANA>, default UTC).
 */
nativeRouter.get("/friends", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const tz = safeTimeZone(req.query.tz);
  const blocked = await blockedIds(userId);
  const rows = await prisma.friendship.findMany({
    where: { OR: [{ requesterId: userId }, { addresseeId: userId }] },
    include: { requester: true, addressee: true },
    orderBy: { createdAt: "desc" },
  });
  const sharing = rows
    .filter((r) => r.status === "accepted")
    .map((r) => (r.requesterId === userId ? r.addressee : r.requester))
    .filter((u) => u.shareVisits && !blocked.has(u.id))
    .map((u) => u.id);
  const counts = await spotCounts(sharing, tz);
  const muted = await mutedIds(userId);
  const friends = [], incoming = [], outgoing = [];
  for (const r of rows) {
    const other = r.requesterId === userId ? r.addressee : r.requester;
    if (blocked.has(other.id)) continue;
    const entry = { ...person(other), since: r.createdAt };
    if (r.status === "accepted") friends.push({ ...entry, ...counts.get(other.id), muted: muted.has(other.id) });
    else if (r.addresseeId === userId) incoming.push(entry);
    else outgoing.push(entry);
  }
  // Requests carry who they are to you: friends you have in common, and how many spots they've logged (only if they
  // share their visits), so saying yes isn't a guess.
  if (incoming.length) {
    const mine = new Set(friends.map((f) => f.id));
    const ids = incoming.map((i) => i.id);
    const [links, theirPlaces, sharers] = await Promise.all([
      prisma.friendship.findMany({ where: { status: "accepted", OR: [{ requesterId: { in: ids } }, { addresseeId: { in: ids } }] }, select: { requesterId: true, addresseeId: true } }),
      prisma.visitEntry.groupBy({ by: ["userId", "applePlaceId", "customName", "city", "customArea"], where: { userId: { in: ids }, verdict: { not: null }, justMe: false } }),
      prisma.user.findMany({ where: { id: { in: ids }, shareVisits: true }, select: { id: true } }),
    ]);
    const sharing = new Set(sharers.map((u) => u.id));
    for (const i of incoming as (typeof incoming[number] & { mutualFriends?: number; spots?: number })[]) {
      i.mutualFriends = links.filter((l) => (l.requesterId === i.id && mine.has(l.addresseeId)) || (l.addresseeId === i.id && mine.has(l.requesterId))).length;
      if (sharing.has(i.id)) i.spots = distinctPlaces(theirPlaces.filter((p) => p.userId === i.id));
    }
  }
  res.json({ friends, incoming, outgoing });
});

/**
 * A friend's profile: their numbers, cities, eating type, favourites and visits. Only between accepted friends
 * with no block either way (else 404); only `friend` and `sharing: false` when they don't share their visits.
 * ?tz=<IANA> is the viewer's zone, for "this month".
 */
// ---------- Taste twin ----------
// The friend whose verdicts line up with yours on the places you've both been. Only friends who share their
// visits, never anyone blocked either way.

/**
 * "Download my spots": everything you've put into Chili. JSON by default (profile, every visit, every list);
 * ?format=csv for one spreadsheet row per visit. Ten a day is plenty.
 */
const exportsLimit = slidingWindow(10, 24 * 60 * 60_000, "native.exportsLimit");
nativeRouter.get("/me/export", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!exportsLimit.take(userId)) return res.status(429).json(TOO_MANY);
  const [user, visits, lists] = await Promise.all([
    prisma.user.findUnique({ where: { id: userId }, select: { displayName: true, email: true, friendCode: true, homeCity: true, createdAt: true, ageAt: true, ageHow: true } }),
    prisma.visitEntry.findMany({ where: { userId, verdict: { not: null } }, orderBy: { visitDate: "desc" } }),
    prisma.placeList.findMany({ where: { userId }, orderBy: { createdAt: "asc" }, include: { items: { orderBy: { position: "asc" } } } }),
  ]);
  if (!user) return res.status(404).json({ error: "Account not found." });
  const stamp = new Date().toISOString().slice(0, 10);
  res.set("Cache-Control", "no-store");
  if (req.query.format === "csv") {
    res.set("Content-Disposition", `attachment; filename="chili-spots-${stamp}.csv"`);
    return res.type("text/csv; charset=utf-8").send(visitsCsv(visits));
  }
  const said = await prisma.chatMessage.findMany({ where: { userId: me(req).userId }, orderBy: { createdAt: "asc" }, include: { card: { select: { place: true, link: true } }, trip: { select: { trip: true } }, room: { select: { crew: { select: { name: true } } } } } });
  const sent = await prisma.sentReel.findMany({ where: { userId, doneAt: null }, orderBy: { createdAt: "asc" } });
  const told = await prisma.notice.findMany({ where: { userId }, orderBy: { createdAt: "asc" }, select: { createdAt: true, title: true, text: true } });
  const named = await prisma.linkPlace.findMany({ where: { userId }, orderBy: { at: "asc" } });
  res.set("Content-Disposition", `attachment; filename="chili-${stamp}.json"`);
  res.json({
    app: "Chili",
    exportedAt: new Date().toISOString(),
    profile: { name: user.displayName, email: user.email, friendCode: user.friendCode, homeCity: user.homeCity, joined: user.createdAt, ...(user.ageAt ? { over16: { at: user.ageAt, how: user.ageHow } } : {}) },
    visits: visits.map(exportVisit),
    lists: lists.map((l) => ({ name: l.name, places: l.items.map((i) => i.place) })),
    // Your side of your chats. What friends wrote is theirs.
    reels: sent.map((r) => ({ at: r.createdAt, names: r.names, city: r.city, link: r.link })),
    notices: told.map((n) => ({ at: n.createdAt, title: n.title, text: n.text })),
    posts: named.map((n) => ({ at: n.at, link: n.link, place: n.name })),
    messages: said.map((m) => ({ at: m.createdAt, kind: m.kind, text: m.text, crew: m.room.crew?.name ?? null, place: placeNameOf(m.card?.place) || null, trip: m.kind === "trip" ? m.trip?.trip ?? null : null, link: m.card?.link ?? null, editedAt: m.editedAt })),
  });
});

/** Read: it doesn't come up again. */
nativeRouter.post("/me/notices/:id/seen", requireAuth, async (req, res) => {
  await prisma.notice.updateMany({ where: { id: req.params.id, userId: me(req).userId, seenAt: null }, data: { seenAt: new Date() } });
  res.json({ ok: true });
});

nativeRouter.get("/me/taste-twin", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const blocked = await blockedIds(userId);
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
    include: { requester: true, addressee: true },
  });
  const friends = rows
    .map((r) => (r.requesterId === userId ? r.addressee : r.requester))
    .filter((u) => u.shareVisits && !blocked.has(u.id));
  if (!friends.length) return res.json({ twin: null, friends: [] });
  const select = { userId: true, applePlaceId: true, customName: true, customCategory: true, city: true, lat: true, lng: true, verdict: true, visitDate: true };
  const visits = await prisma.visitEntry.findMany({
    where: { verdict: { not: null }, OR: [{ userId }, { userId: { in: friends.map((f) => f.id) }, justMe: false, ...NOT_REPORTED }] },
    select,
    orderBy: { visitDate: "desc" },
    take: 50_000,
  });
  const mine = visits.filter((v) => v.userId === userId);
  const matches = friends.map((f) => ({ friend: person(f), match: compareTaste(mine, visits.filter((v) => v.userId === f.id)) }));
  const best = pickTwin(matches);
  res.json({
    twin: best ? { friend: best.friend, ...best.match } : null,
    friends: matches
      .filter((m) => m.match.shared > 0)
      .sort((a, b) => b.match.shared - a.match.shared)
      .map((m) => ({ friend: m.friend, shared: m.match.shared, agreement: m.match.agreement })),
  });
});

// ---------- Calendar: bookings marked "Not a visit" ----------
// Kept on the account so a new phone (or a second one) hides them too. Keys are SHA-256 hashes made on the
// phone from the event's own id and start time; nothing from the calendar itself reaches the server.

const calendarKey = z.string().regex(/^[a-f0-9]{64}$/);
const MAX_CALENDAR_HIDES = 5000;

nativeRouter.get("/calendar/hidden", requireAuth, async (req, res) => {
  const rows = await prisma.calendarHide.findMany({ where: { userId: me(req).userId }, select: { key: true }, take: MAX_CALENDAR_HIDES });
  res.json({ keys: rows.map((r) => r.key) });
});

nativeRouter.put("/calendar/hidden/:key", requireAuth, async (req, res) => {
  const key = calendarKey.safeParse(req.params.key);
  if (!key.success) return res.status(400).json({ error: "Not a booking key." });
  const userId = me(req).userId;
  if ((await prisma.calendarHide.count({ where: { userId } })) >= MAX_CALENDAR_HIDES) {
    return res.status(409).json({ error: "That's a lot of hidden bookings already." });
  }
  await prisma.calendarHide.upsert({ where: { userId_key: { userId, key: key.data } }, create: { userId, key: key.data }, update: {} });
  res.json({ ok: true });
});

nativeRouter.delete("/calendar/hidden/:key", requireAuth, async (req, res) => {
  await prisma.calendarHide.deleteMany({ where: { userId: me(req).userId, key: String(req.params.key) } });
  res.status(204).end();
});

nativeRouter.get("/friends/:id/profile", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = String(req.params.id);
  const notFound = () => res.status(404).json({ error: "Not found" });
  if (other === userId) return notFound();
  const [blocked, link, friend] = await Promise.all([
    blockedIds(userId),
    prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: userId, addresseeId: other }, { requesterId: other, addresseeId: userId }] },
      select: { id: true },
    }),
    prisma.user.findUnique({ where: { id: other }, select: { id: true, displayName: true, avatarAt: true, username: true, shareVisits: true, timeZone: true, publicProfile: true } }),
  ]);
  if (!friend || !link || blocked.has(other)) return notFound();
  // Everyone sees how many friends they have; only a public account's list opens (GET /friends/:id/friends).
  const friendCount = await prisma.friendship.count({ where: { status: "accepted", OR: [{ requesterId: other }, { addresseeId: other }] } });
  const account = { publicProfile: friend.publicProfile, friendCount, muted: (await mutedIds(userId)).has(other) };
  if (!friend.shareVisits) return res.json({ friend: person(friend), sharing: false, ...account });
  res.json({ friend: person(friend), sharing: true, ...account, ...(await passportFor(userId, friend, "friend", req.query.tz, langFrom(req.get("accept-language")))) });
});

/**
 * Someone's numbers, cities, type, favourites and visits, for a viewer who may see them. Friends get the day of each
 * visit. A follower or a stranger gets only the month, and nothing else that would say when.
 */
export async function passportFor(userId: string, owner: { id: string; timeZone: string | null }, near: Closeness, tz: unknown, lang: Lang = "en") {
  const other = owner.id, close = near === "friend" || near === "self";

  // The ones you're asked about and haven't rated are marked, for apps that still wait with them (lib/sealed.ts).
  const [visits, sealedRows, mine] = await Promise.all([
    prisma.visitEntry.findMany({ where: { userId: other, verdict: { not: null }, justMe: false, ...NOT_REPORTED }, orderBy: [{ visitDate: "desc" }, { createdAt: "desc" }] }),
    prisma.visitEntry.findMany({ where: { userId: other, ...sealedFor(userId) }, select: { id: true } }),
    prisma.visitEntry.findMany({ where: { userId, verdict: { not: null } }, orderBy: [{ visitDate: "desc" }, { createdAt: "desc" }], take: 3000 }),
  ]);
  const sealed = new Set(sealedRows.map((v) => v.id));
  // "You've both been": only on this friend's page, every place the two of you have logged.
  const both = sharedPlaces(mine, visits);
  // Their type reads their week in their own zone (the one their phone last sent), not the viewer's.
  const { a, creds } = await archetypeFor(other, validTimeZone(owner.timeZone) ?? "UTC", { forOthers: true, lang });
  const stats = profileStats(visits, new Date(), safeTimeZone(tz));
  return {
    stats: close ? stats : { ...stats, since: stats.since && `${stats.since.slice(0, 7)}-01T00:00:00.000Z` },
    cities: cityBreakdown(visits),
    type: { key: a.key, name: a.title, card: cardFor(a.key), creds: (close ? creds : []).slice(0, 3).map(({ key, title, fact, quip }) => ({ key, title, fact, quip })) },
    favourites: favouritePlaces(visits, 12).map((v) => placeFor(visitPlace(v), v, close)),
    // How close your verdicts are on the places you've both been, and why (both loved, where you split).
    taste: tasteSummary(compareTaste(mine, visits)),
    bothBeenCount: both.length,
    bothBeen: both.slice(0, 200).map((b) => ({
      place: serializeVisit(b.mine).place,
      mine: b.mine.verdict,
      theirs: b.theirs.verdict,
      myVisits: b.myCount,
      theirVisits: b.theirCount,
      ...(close ? { lastAt: b.at } : {}),
    })),
    visits: visits.slice(0, 300).map((v) => ({
      visitId: close ? v.id : mask(v.id),
      ...(sealed.has(v.id) ? { sealed: true } : {}),
      place: placeFor(serializeVisit(v).place, v, close),
      verdict: v.verdict,
      note: v.note,
      ...(close ? { visitDate: v.visitDate, createdAt: v.createdAt } : { month: monthOf(v.visitDate) }),
    })),
  };
}

/**
 * A friend's friends, so you can ask them to be friends too (like Instagram). Only for an accepted friend with a public
 * account; a private one answers hidden: true. Anyone blocked either way (by you or by them) is left out, and so are you. Each person
 * comes with where you stand: "friend", "requested" (you asked), "incoming" (they asked you) or "none".
 */
nativeRouter.get("/friends/:id/friends", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = String(req.params.id);
  if (other === userId) return res.status(404).json({ error: "Not found" });
  const [blocked, link, friend] = await Promise.all([
    blockedIds(userId),
    prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: userId, addresseeId: other }, { requesterId: other, addresseeId: userId }] },
      select: { id: true },
    }),
    prisma.user.findUnique({ where: { id: other }, select: { id: true, publicProfile: true } }),
  ]);
  if (!friend || !link || blocked.has(other)) return res.status(404).json({ error: "Not found" });
  if (!friend.publicProfile) return res.json({ hidden: true, people: [] });
  const theirs = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: other }, { addresseeId: other }] },
    select: { requesterId: true, addresseeId: true },
  });
  const ids = theirs.map((f) => (f.requesterId === other ? f.addresseeId : f.requesterId)).filter((id) => id !== userId && !blocked.has(id));
  if (ids.length === 0) return res.json({ hidden: false, people: [] });
  const [users, mineRows] = await Promise.all([
    prisma.user.findMany({ where: { id: { in: ids }, bannedAt: null }, select: { id: true, displayName: true, avatarAt: true, username: true } }),
    prisma.friendship.findMany({
      where: { OR: [{ requesterId: userId, addresseeId: { in: ids } }, { addresseeId: userId, requesterId: { in: ids } }] },
      select: { requesterId: true, addresseeId: true, status: true },
    }),
  ]);
  res.json({ hidden: false, people: friendsOfFriend(userId, users, mineRows).map(({ u, status }) => ({ ...person(u), status })) });
});

/**
 * A friend's take on one visit: the verdict, when, what it was and the vibe, what they ordered, and their note. Photos,
 * who they went with and what they paid only when they've chosen to share those with friends.
 */
nativeRouter.get("/friends/:id/visits/:visitId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = String(req.params.id);
  const notFound = () => res.status(404).json({ error: "Not found" });
  if (other === userId) return notFound();
  const [blocked, link, friend, v] = await Promise.all([
    blockedIds(userId),
    prisma.friendship.findFirst({
      where: { status: "accepted", OR: [{ requesterId: userId, addresseeId: other }, { requesterId: other, addresseeId: userId }] },
      select: { id: true },
    }),
    prisma.user.findUnique({ where: { id: other }, select: { id: true, displayName: true, avatarAt: true, shareVisits: true, sharePhotos: true, shareCompany: true, shareSpend: true } }),
    prisma.visitEntry.findFirst({ where: { id: String(req.params.visitId), userId: other, verdict: { not: null }, justMe: false, ...NOT_REPORTED } }),
  ]);
  if (!friend || !link || blocked.has(other) || !friend.shareVisits || !v) return notFound();
  res.json({ friend: person(friend), visit: await takeFor(userId, friend, v, "friend") });
});

/** A place nobody gave an id or a name falls back to the visit's own id, which says when it was logged. */
const placeFor = <P extends { key: string }>(place: P, v: { id: string }, close: boolean): P => (close || place.key !== v.id ? place : { ...place, key: mask(v.id) });

/** One visit as `userId` may see it. Who they went with and what they paid are for friends alone, never a follower. */
export async function takeFor(userId: string, friend: { id: string; sharePhotos: boolean; shareCompany: boolean; shareSpend: boolean }, v: VisitEntry, near: Closeness) {
  const other = friend.id, close = near === "friend" || near === "self";
  const answers = (v.answers ?? {}) as Record<string, unknown>;
  const text = (k: string) => (typeof answers[k] === "string" ? (answers[k] as string).trim() : "");
  let media = friend.sharePhotos && v.clientKey && hasR2
    ? await prisma.cloudPhoto.findMany({ where: { userId: other, visitClientKey: v.clientKey, uploaded: true }, orderBy: [{ position: "asc" }, { createdAt: "asc" }], take: 15 })
    : [];
  // A file can say where and when it was taken: anyone but a friend gets it from us, cleaned (lib/cleanMedia.ts).
  if (!close) {
    const ok = await Promise.all(media.map((p) => canClean(p, readRange)));
    media = media.filter((_, i) => ok[i]);
  }
  const social = (await socialCounts(userId, [v.id])).get(v.id);
  // A shared visit you were at too: the app shows the two of you together (everyone's take, photos, the bill).
  const together = v.outingId
    ? await prisma.outingMember.findFirst({ where: { outingId: v.outingId, userId, status: { in: ["invited", "joined"] } }, select: { outingId: true, status: true, createdAt: true } })
    : null;
  // What they saw and where, remembered so "because of you" is only ever true. Not a visit they were both at.
  if (!together && close) void noteTakeSeen(userId, v).catch((e) => console.warn("Take not noted:", (e as Error).message));
  return {
    ...social,
    visitId: close ? v.id : mask(v.id),
    ...(together ? { outingId: together.outingId, withYou: true, ...(isSealed(together) ? { sealed: true } : {}) } : {}),
    place: placeFor(serializeVisit(v).place, v, close),
    verdict: v.verdict,
    ...(close ? { visitDate: v.visitDate } : { month: monthOf(v.visitDate) }),
    // Named while setting up, from before they had Chili: the date above only keeps it out of this year's counts.
    ...(text("When") === "Before Chili" ? { undated: true } : {}),
    moment: v.moment,
    vibes: v.vibes,
    ...visitDishes(answers),
    note: v.note,
    ...(close && friend.shareCompany && v.withNames.length ? { withNames: v.withNames } : {}),
    ...(close && friend.shareSpend && (text("cost") || text("costTable")) ? { spend: text("cost") || text("costTable") } : {}),
    media: await Promise.all(media.map(async (p) => ({
      id: close ? p.id : mask(p.id), kind: p.contentType.startsWith("video/") ? "video" : "photo", contentType: p.contentType,
      url: close ? await downloadUrl(p.objectKey) : `/api/native/people/${other}/visits/${mask(v.id)}/media/${mask(p.id)}`,
    }))),
    // So the app can say why there are no photos: none taken, or not shared.
    photosShared: friend.sharePhotos,
  };
}

// Guessing friend codes or sweeping the user base by contact hashes: a person needs a handful of these a day, not hundreds.
const inviteTries = slidingWindow(20, 3_600_000, "native.inviteTries");        // 20 codes an hour
const codeMisses = slidingWindow(10, 24 * 3_600_000, "native.codeMisses");   // 10 wrong codes a day: plenty for typos, useless for guessing
const matchTries = slidingWindow(10, 24 * 3_600_000, "native.matchTries");   // 10 contact lookups a day (up to 3,000 hashes each)
const requestTries = slidingWindow(60, 24 * 3_600_000, "native.requestTries"); // 60 friend requests a day
const reportTries = slidingWindow(30, 24 * 3_600_000, "native.reportTries");  // 30 reports a day

/**
 * Typing someone's friend code sends them a friend request: they say yes before either of you sees the other's
 * spots. If they'd already asked you, it's a yes straight away. Opening someone's own invite link (signed `key`, from
 * their Share invite) after tapping Accept makes you friends at once: they sent it, you said yes. The demo friend
 * (CHILIDEMO, for App Review and new accounts) always says yes.
 * `status` is "friends" or "requested". Apps before 1.3 (38) read only `friend` and send no key.
 */
/**
 * Who sent this invite, for the app's first screen ("Anousha saved you a seat"). No sign-in: a new person opens it
 * before they have an account. Only the first name, the same as the public invite page shows. Wrong codes count
 * against the same per-IP limit as that page.
 */
nativeRouter.get("/invite/:code", async (req, res) => {
  const inviter = await findInviter(cleanInviteCode(req.params.code), req.ip || "unknown");
  res.set("Cache-Control", "no-store").json({ name: firstNameOf(inviter?.displayName) });
});

const threeTries = slidingWindow(60, 24 * 3_600_000, "native.threeTries");
/** Your three places, ready to send: your own invite link, with them on it. */
nativeRouter.put("/three", requireAuth, async (req, res) => {
  const userId = me(req).userId, body = threeBody.safeParse(req.body);
  if (!env.shareThree) return res.status(404).json({ error: "That's switched off for now." });
  if (!body.success) return res.status(400).json({ error: "Those places didn't come through. Try again." });
  if (!threeTries.take(userId)) return res.status(429).json(TOO_MANY);
  const u = await prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { friendCode: true, inviteCode: true } });
  const code = u.friendCode ?? u.inviteCode;
  if (!code) return res.status(409).json({ error: "Your invite isn't ready yet. Try again in a moment." });
  const token = await saveThree(userId, body.data.places);
  res.json({ url: `${env.publicWebBase}/invite/${code}?k=${inviteKey(userId)}&t=${token}` });
});

/**
 * Who joined Chili through you, for the perks card: how many, and the ones you're friends with by name. Anyone you
 * aren't friends with is only in the count.
 */
nativeRouter.get("/me/invited", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const all = await invitedPeopleOf(userId);
  const blocked = await blockedIds(userId);
  const friends = all.filter((p) => p.isFriend && !blocked.has(p.id));
  const users = await prisma.user.findMany({ where: { id: { in: friends.map((p) => p.id) } } });
  const byId = new Map(users.map((u) => [u.id, u]));
  res.set("Cache-Control", "private, no-store").json({
    count: all.length,
    people: friends.flatMap((p) => {
      const u = byId.get(p.id);
      return u ? [{ ...person(u), joinedAt: p.joinedAt }] : [];
    }),
  });
});

nativeRouter.post("/friends/invite", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!codeMisses.allowed(userId) || !inviteTries.take(userId)) return res.status(429).json(TOO_MANY);
  const code = normaliseCode(String(req.body?.code ?? ""));
  if (code.length < 4) return res.status(400).json({ error: "That code doesn't look right. It's a name and a number, like MAYA4821." });
  const inviter = await findByCode(code);
  const noOne = () => {
    codeMisses.hit(userId);
    return res.status(404).json({ error: "No one has that code. Check the spelling and the number." });
  };
  if (!inviter) return noOne();
  if (inviter.id === userId) return res.status(400).json({ error: "That's your own code. Send it to a friend." });
  if ((await blockedIds(userId)).has(inviter.id)) return noOne();
  // A visit's own link, carried through the App Store as an invite (routes/pages.ts): 1.3.5 can't read any other kind on its
  // first screen. Its key is that link's one-use token, so this does what opening the link does, and the visit is there.
  // Used up, run out or somebody else's: below, it's an ordinary request that needs a yes.
  const key = req.body?.key;
  if (typeof key === "string" && /^[A-Za-z0-9_-]{16}$/.test(key) && (await prisma.outingGuest.count({ where: { token: key, invitedById: inviter.id } }))) {
    const got = await claimLink(userId, key);
    // 409: friends, and the visit turns up here once it's been saved.
    if (got.status === 200 || got.status === 409) return res.json({ friend: person(inviter), status: "friends" });
  }
  if (inviter.friendCode === DEMO_FRIEND_CODE || validInviteKey(inviter.id, req.body?.key)) {
    // Their own link: no yes needed from them, so they hear "<Name> added you on Chili" instead.
    const added = await befriend(inviter.id, userId);
    if (inviter.friendCode !== DEMO_FRIEND_CODE) {
      const joined = await creditInvite(userId, inviter.id);
      if (added) void pushFriendEvent(inviter.id, userId, "added", joined ? await invitedCountOf(inviter.id).catch(() => 0) : 0);
    }
    return res.json({ friend: person(inviter), status: "friends" });
  }
  const status = await requestOrAccept(userId, inviter.id);
  if (inviter.friendCode !== DEMO_FRIEND_CODE) await creditInvite(userId, inviter.id);
  res.json({ friend: person(inviter), status });
});

/** Asks `other` to be friends, or says yes if they already asked. "friends" or "requested". */
export async function requestOrAccept(userId: string, other: string): Promise<"friends" | "requested"> {
  const theirs = await prisma.friendship.updateMany({ where: { requesterId: other, addresseeId: userId, status: "pending" }, data: { status: "accepted" } });
  if (theirs.count > 0) {
    await clearFollows(userId, other);
    await nowFriends(userId, other);
    void pushFriendEvent(other, userId, "yes");
    return "friends";
  }
  if (await prisma.friendship.findFirst({ where: { requesterId: other, addresseeId: userId, status: "accepted" } })) return "friends";
  const mine = await prisma.friendship.findFirst({ where: { requesterId: userId, addresseeId: other } });
  if (mine) return mine.status === "accepted" ? "friends" : "requested";
  try {
    // Their link may be making them friends this very moment: then there's nothing to ask.
    const friends = await oneAtATime(userId, other, async (db) => {
      if (await db.friendship.findFirst({ where: { requesterId: other, addresseeId: userId, status: "accepted" } })) return true;
      await db.friendship.create({ data: { requesterId: userId, addresseeId: other, status: "pending" } });
      return false;
    });
    if (friends) return "friends";
    void pushFriendEvent(other, userId, "request");
  } catch (e) {
    if (!isDuplicate(e)) throw e;   // a double tap already sent it
  }
  return "requested";
}

const isDuplicate = (e: unknown) => e instanceof Prisma.PrismaClientKnownRequestError && e.code === "P2002";

/**
 * Find friends from your contacts. The phone sends sha256 hashes of the email addresses in your contacts,
 * never the addresses or names, and we only answer with people already on Chili. Hashes aren't stored.
 */
nativeRouter.post("/friends/match", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  if (!matchTries.take(userId)) return res.status(429).json(TOO_MANY);
  const body = z.object({ hashes: z.array(z.string().regex(/^[a-f0-9]{64}$/)).max(3000) }).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Couldn't read your contacts." });
  const hashes = [...new Set(body.data.hashes)];
  if (hashes.length === 0) return res.json({ people: [] });
  const blocked = await blockedIds(userId);
  const found = await prisma.user.findMany({
    where: { OR: [{ emailHash: { in: hashes } }, { phoneHash: { in: hashes } }], id: { not: userId } },
    select: { id: true, displayName: true, avatarAt: true, emailHash: true, phoneHash: true },
    take: 300,
  });
  const ids = found.map((u) => u.id).filter((id) => !blocked.has(id));
  const links = await prisma.friendship.findMany({
    where: { OR: [{ requesterId: userId, addresseeId: { in: ids } }, { addresseeId: userId, requesterId: { in: ids } }] },
  });
  const people = found.filter((u) => !blocked.has(u.id)).map((u) => {
    const l = links.find((x) => x.requesterId === u.id || x.addresseeId === u.id);
    const status = !l ? "none" : l.status === "accepted" ? "friends" : l.requesterId === userId ? "requested" : "incoming";
    // Which of the phone's hashes matched, so it can show the contact's own name.
    const matched = u.phoneHash && hashes.includes(u.phoneHash) ? u.phoneHash : u.emailHash;
    return { ...person(u), emailHash: matched, status };
  });
  // Contacts not on Chili yet: remember their hashes, so this person hears when one of them joins.
  const matchedHashes = new Set(found.flatMap((u) => [u.emailHash, u.phoneHash]).filter(Boolean));
  void watchContacts(userId, hashes.filter((h) => !matchedHashes.has(h))).catch(() => {});
  res.json({ people });
});

/** Ask someone to be friends. If they already asked you, you're friends. */
nativeRouter.post("/friends/:userId/request", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = req.params.userId;
  if (other === userId) return res.status(400).json({ error: "That's you." });
  if (!requestTries.take(userId)) return res.status(429).json(TOO_MANY);
  const target = await prisma.user.findUnique({ where: { id: other }, select: { id: true } });
  if (!target || (await blockedIds(userId)).has(other)) return res.status(404).json({ error: "That person isn't on Chili any more." });
  res.json({ status: await requestOrAccept(userId, other) });
});

nativeRouter.post("/friends/:userId/accept", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const r = await prisma.friendship.updateMany({
    where: { requesterId: req.params.userId, addresseeId: userId, status: "pending" },
    data: { status: "accepted" },
  });
  if (r.count === 0) return res.status(404).json({ error: "That request is no longer open." });
  await clearFollows(userId, req.params.userId);
  await nowFriends(userId, req.params.userId);
  void pushFriendEvent(req.params.userId, userId, "yes");
  res.status(204).end();
});

nativeRouter.delete("/friends/:userId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  await prisma.friendship.deleteMany({
    where: { OR: [{ requesterId: userId, addresseeId: req.params.userId }, { requesterId: req.params.userId, addresseeId: userId }] },
  });
  await clearFollows(userId, req.params.userId);
  res.status(204).end();
});

/** Friends' recent visits. Excludes anyone blocked either way and anyone who turned sharing off. */
nativeRouter.get("/feed", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const blocked = await blockedIds(userId);
  const rows = await prisma.friendship.findMany({
    where: { status: "accepted", OR: [{ requesterId: userId }, { addresseeId: userId }] },
    select: { requesterId: true, addresseeId: true },
  });
  // Muted friends leave your feed (they aren't told).
  const muted = await mutedIds(userId);
  const friendIds = rows.map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId)).filter((id) => !blocked.has(id) && !muted.has(id));
  // ?following=1 (apps with following): everyone you follow, not only friends. Those get a month, never a day.
  const friendSet = new Set(friendIds);
  if (req.query.following === "1" && env.follows) {
    const more = (await followingIds(userId)).filter((id) => !friendSet.has(id) && !blocked.has(id) && !muted.has(id));
    const banned = new Set((await prisma.user.findMany({ where: { id: { in: more }, bannedAt: { not: null } }, select: { id: true } })).map((u) => u.id));
    friendIds.push(...more.filter((id) => !banned.has(id)));
  }
  const before = typeof req.query.before === "string" ? new Date(unmask(req.query.before)) : undefined;
  const PAGE = 40;
  const visits = await prisma.visitEntry.findMany({
    where: {
      userId: { in: friendIds },
      user: { shareVisits: true },
      verdict: { not: null },
      justMe: false, ...NOT_REPORTED,
      ...(before && Number.isFinite(before.getTime()) ? { createdAt: { lt: before } } : {}),
    },
    include: { user: { select: { id: true, displayName: true, avatarAt: true, username: true } } },
    orderBy: { createdAt: "desc" },
    take: PAGE,
  });
  // Visits you were at too ("with you"): shared visits you're tagged in or rated yourself.
  const outingIds = [...new Set(visits.map((v) => v.outingId).filter((x): x is string => !!x))];
  const mine = outingIds.length
    ? new Map((await prisma.outingMember.findMany({ where: { userId, outingId: { in: outingIds }, status: { in: ["invited", "joined"] } }, select: { outingId: true, status: true, createdAt: true } })).map((m) => [m.outingId, m]))
    : new Map<string, { status: string; createdAt: Date }>();
  const social = await socialCounts(userId, visits.map((v) => v.id));
  res.json({
    items: visits.map((v) => ({
      ...social.get(v.id),
      visitId: friendSet.has(v.userId) ? v.id : mask(v.id),
      friend: person(v.user),
      place: placeFor(serializeVisit(v).place, v, friendSet.has(v.userId)),
      verdict: v.verdict,
      note: v.note,
      ...(friendSet.has(v.userId) ? { visitDate: v.visitDate, createdAt: v.createdAt } : { month: monthOf(v.visitDate) }),
      ...(v.outingId && mine.has(v.outingId) ? { outingId: v.outingId, withYou: true, ...(isSealed(mine.get(v.outingId)) ? { sealed: true } : {}) } : {}),
    })),
    // Older posts: pass this back as ?before=. Null at the end. With following it's unreadable: the last one may be a stranger's.
    nextBefore: visits.length < PAGE ? null : req.query.following === "1" ? mask(visits[PAGE - 1].createdAt.toISOString()) : visits[PAGE - 1].createdAt,
  });
});

// ---------- Safety: report and block ----------

nativeRouter.post("/reports", requireAuth, async (req, res) => {
  const body = z.object({
    visitId: z.string().max(400).optional(),
    userId: z.string().max(100).optional(),
    commentId: z.string().max(400).optional(),
    messageId: z.string().max(100).optional(),
    crewId: z.string().max(100).optional(),
    reason: z.enum(REASONS),
    details: z.string().trim().max(500).optional(),
  }).refine((b) => b.visitId || b.userId || b.commentId || b.messageId || b.crewId).safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "Choose a reason for this report." });
  if (body.data.visitId) body.data.visitId = unmask(body.data.visitId);
  if (body.data.commentId) body.data.commentId = unmask(body.data.commentId);
  const reporterId = me(req).userId;
  if (!reportTries.take(reporterId)) return res.status(429).json(TOO_MANY);
  let reportedUserId = body.data.userId;
  let commentText: string | null = null;
  let crewId: string | null = null;
  if (body.data.crewId) {
    // A whole crew, by somebody in it: its name, and the last things said that they could see, so there's something to judge.
    const crew = await prisma.crew.findFirst({ where: { id: body.data.crewId, members: { some: { userId: reporterId } } }, select: { id: true, name: true, chat: { select: { id: true, seats: { where: { userId: reporterId }, select: { joinedAt: true } } } } } });
    if (!crew) return res.status(404).json({ error: "That crew isn't there any more." });
    const from = crew.chat?.seats[0]?.joinedAt;
    const said = from ? await prisma.chatMessage.findMany({ where: { roomId: crew.chat!.id, kind: "text", createdAt: { gte: from }, userId: { notIn: [...(await blockedIds(reporterId))] } }, orderBy: { createdAt: "desc" }, take: 10, select: { text: true, user: { select: { displayName: true } } } }) : [];
    crewId = crew.id;
    commentText = [crew.name, ...said.reverse().map((m) => `${m.user.displayName ?? "Someone"}: ${m.text}`)].join("\n").slice(0, 4_000);
    reportedUserId = undefined;
    body.data.visitId = undefined; body.data.commentId = undefined; body.data.messageId = undefined;
  } else if (body.data.messageId) {
    // Only someone in the chat can report what was said in it. Still possible after a block, which hides the chat.
    const m = await prisma.chatMessage.findFirst({
      where: { id: body.data.messageId, room: { seats: { some: { userId: reporterId } } } },
      select: { userId: true, text: true, card: { select: { place: true, link: true } }, trip: { select: { trip: true } }, vote: { select: { options: true } } },
    });
    if (!m) return res.status(404).json({ error: "That message isn't there any more." });
    reportedUserId = m.userId;
    const asked = Array.isArray(m.vote?.options) ? m.vote.options.map((o) => placeNameOf((o as { place?: unknown }).place)).join(", ") : "";
    commentText = m.text ?? [placeNameOf(m.card?.place), m.card?.link, (m.trip?.trip as { title?: string } | undefined)?.title, asked].filter(Boolean).join(" ");
    body.data.visitId = undefined;
    body.data.commentId = undefined;
  } else if (body.data.commentId) {
    const c = await prisma.visitComment.findUnique({ where: { id: body.data.commentId }, select: { userId: true, visitId: true, text: true } });
    if (!c) return res.status(404).json({ error: "That comment is no longer there." });
    reportedUserId = c.userId;
    body.data.visitId = c.visitId;
    commentText = c.text;
  } else if (body.data.visitId) {
    const v = await prisma.visitEntry.findUnique({ where: { id: body.data.visitId }, select: { userId: true } });
    if (!v) return res.status(404).json({ error: "That post is no longer available." });
    reportedUserId = v.userId;
  } else if (reportedUserId) {
    const u = await prisma.user.findUnique({ where: { id: reportedUserId }, select: { id: true } });
    if (!u) return res.status(404).json({ error: "That person isn't on Chili any more." });
  }
  if (reportedUserId === reporterId) return res.status(400).json({ error: "You can delete your own posts instead." });
  // The same thing reported twice by one person is one report, so the editors' count of who said so is true.
  const same = await prisma.contentReport.findFirst({
    where: {
      reporterId, status: "open", messageId: body.data.messageId ?? null, commentId: body.data.commentId ?? null,
      visitId: body.data.visitId ?? null, reportedUserId: reportedUserId ?? null, crewId,
    },
    select: { id: true, reason: true },
  });
  // Said again with a stronger reason: that counts, and somebody hears about it.
  if (same && weight(body.data.reason) <= weight(same.reason)) return res.status(201).json({ received: true });
  const report = same ? await prisma.contentReport.update({ where: { id: same.id }, data: { reason: body.data.reason, ...(body.data.details ? { details: body.data.details } : {}) } }) : await prisma.contentReport.create({
    data: {
      reporterId, visitId: body.data.visitId ?? null, reportedUserId: reportedUserId ?? null, reason: body.data.reason, details: body.data.details ?? null,
      commentId: body.data.commentId ?? null, commentText, messageId: body.data.messageId ?? null, crewId,
    },
  });
  res.status(201).json({ received: true });
  // It's hidden from everyone already (lib/moderation.ts); somebody still has to look, within 48 hours.
  const details = report.commentText ? `${report.crewId ? "Crew" : report.messageId ? "Message" : "Comment"}: "${report.commentText}"${report.details ? ` / ${report.details}` : ""}` : report.details;
  sendReportAlert({ id: report.id, reason: report.reason, details, visitId: report.visitId, reportedUserId: report.reportedUserId })
    .catch((e) => console.error("report alert", e));
  tellEditorsOfReport(report).catch((e) => console.error("report push", e));
});

nativeRouter.get("/blocks", requireAuth, async (req, res) => {
  const rows = await prisma.blockedUser.findMany({
    where: { blockerId: me(req).userId },
    include: { blocked: { select: { id: true, displayName: true, avatarAt: true } } },
  });
  res.json({ blocked: rows.map((r) => person(r.blocked)) });
});

nativeRouter.post("/blocks/:userId", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const other = req.params.userId;
  if (other === userId) return res.status(400).json({ error: "You can't block yourself." });
  const exists = await prisma.user.findUnique({ where: { id: other }, select: { id: true } });
  if (!exists) return res.status(404).json({ error: "Person not found." });
  await prisma.$transaction([
    prisma.blockedUser.upsert({
      where: { blockerId_blockedId: { blockerId: userId, blockedId: other } },
      create: { blockerId: userId, blockedId: other },
      update: {},
    }),
    prisma.friendship.deleteMany({
      where: { OR: [{ requesterId: userId, addresseeId: other }, { requesterId: other, addresseeId: userId }] },
    }),
    // An invitation nobody answered goes too: hidden by the block, it came back when the block was taken off.
    prisma.outingMember.updateMany({
      where: { status: "invited", acceptedAt: null, OR: [{ userId, invitedById: other }, { userId: other, invitedById: userId }] },
      data: { status: "declined" },
    }),
  ]);
  await clearFollows(userId, other);
  await stirCrewChats([userId, other]);
  // As on Instagram, once you've chosen an account: their likes and comments go from your visits, and yours from theirs.
  const mine = await prisma.user.findUnique({ where: { id: userId }, select: { account: true } });
  if (mine?.account) {
    const pair = { OR: [{ userId, visit: { userId: other } }, { userId: other, visit: { userId } }] };
    await prisma.$transaction([prisma.visitChili.deleteMany({ where: pair }), prisma.visitComment.deleteMany({ where: pair })]);
  }
  res.status(204).end();
});

nativeRouter.delete("/blocks/:userId", requireAuth, async (req, res) => {
  await prisma.blockedUser.deleteMany({ where: { blockerId: me(req).userId, blockedId: req.params.userId } });
  await stirCrewChats([me(req).userId, req.params.userId]);
  res.status(204).end();
});

// ---------- Place index: how many food and drink places a city has ----------

const inflight = new Map<string, Promise<unknown>>();

async function countFromOpenStreetMap(lat: number, lng: number, radiusM: number) {
  const around = `(around:${radiusM},${lat},${lng})`;
  const query = `[out:json][timeout:40];
nwr["amenity"~"^(restaurant|fast_food|food_court)$"]${around}->.r; .r out count;
nwr["amenity"="cafe"]${around}->.c; .c out count;
nwr["amenity"~"^(bar|pub|biergarten)$"]${around}->.b; .b out count;`;
  const res = await fetch("https://overpass-api.de/api/interpreter", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded", "User-Agent": "YourNextSpot/1.0" },
    body: new URLSearchParams({ data: query }),
    signal: AbortSignal.timeout(45_000),
  });
  if (!res.ok) throw new Error(`overpass ${res.status}`);
  const json = (await res.json()) as { elements: { type: string; tags: { total: string } }[] };
  const totals = json.elements.filter((e) => e.type === "count").map((e) => Number(e.tags.total));
  if (totals.length !== 3 || totals.some((n) => !Number.isFinite(n))) throw new Error("overpass shape");
  return { restaurant: totals[0], coffee: totals[1], bar: totals[2] };
}

const indexTries = slidingWindow(20, 3_600_000, "native.indexTries");
/** One decimal place (about 11 km), without a separate "-0.0" cell. */
const gridCoord = (x: number) => {
  const s = x.toFixed(1);
  return s === "-0.0" ? "0.0" : s;
};

nativeRouter.get("/index", requireAuth, async (req, res) => {
  const q = z.object({
    name: z.string().trim().min(1).max(80),
    lat: z.coerce.number().min(-90).max(90),
    lng: z.coerce.number().min(-180).max(180),
  }).safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: "City name and location required." });
  const { name, lat, lng } = q.data;
  // Keyed by the ~10 km grid cell only: the name is whatever the phone sent, so keying on it let anyone make
  // fresh (uncached) Overpass queries just by changing it.
  const key = `${gridCoord(lat)}|${gridCoord(lng)}`;
  let cached = await prisma.cityIndex.findUnique({ where: { key } });
  // Counts saved under the old name|lat|lng keys are just as good for the same cell.
  cached ??= await prisma.cityIndex.findFirst({ where: { key: { endsWith: `|${lat.toFixed(1)}|${lng.toFixed(1)}` } }, orderBy: { updatedAt: "desc" } });
  const fresh = cached && Date.now() - cached.updatedAt.getTime() < 30 * 24 * 3600 * 1000;
  if (fresh) return res.json({ index: cached });
  // Each miss is a heavy OpenStreetMap query: a person gets a few an hour (the app keeps the answer).
  if (!indexTries.take(me(req).userId)) {
    if (cached) return res.json({ index: cached, stale: true });
    return res.status(429).json(TOO_MANY);
  }
  try {
    let job = inflight.get(key) as Promise<{ restaurant: number; coffee: number; bar: number }> | undefined;
    if (!job) {
      job = countFromOpenStreetMap(lat, lng, 15_000);
      inflight.set(key, job);
      job.finally(() => inflight.delete(key)).catch(() => {});
    }
    const counts = await job;
    const index = await prisma.cityIndex.upsert({
      where: { key },
      create: { key, name, ...counts },
      update: { name, ...counts },
    });
    res.json({ index });
  } catch {
    if (cached) return res.json({ index: cached, stale: true });
    res.status(503).json({ error: "Couldn't count this city's spots right now." });
  }
});
