import dotenv from "dotenv";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { proBannerFrom } from "./lib/proBanner.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
// Load the repo-root .env (one level up from /server) and a local .env if present.
dotenv.config({ path: path.resolve(__dirname, "../../.env") });
dotenv.config();

export const DEFAULT_JWT_SECRET = "dev-insecure-secret-change-me";
/** How the sign-in secret looks, for the log at the start: never the secret. */
export const secretLooks = (s: string): "unset" | "short" | "fine" =>
  [DEFAULT_JWT_SECRET, "change-me-to-a-long-random-string"].includes(s.trim()) ? "unset" : s.trim().length < 32 ? "short" : "fine";

/** A whole number from 0. Anything else is a slip while typing, so it's as if it wasn't set. */
export const proAskEvery = (v: string | undefined) => (v && /^\d{1,4}$/.test(v.trim()) ? Number(v) : 1);

// Some of these can be changed while the server runs, on the /switches page (lib/switches.ts): read them from `env` each
// time, never into a constant.
export const env = {
  port: Number(process.env.PORT ?? 8080),
  databaseUrl: process.env.DATABASE_URL ?? "",
  jwtSecret: process.env.JWT_SECRET || DEFAULT_JWT_SECRET,
  clientOrigin: process.env.CLIENT_ORIGIN ?? "http://localhost:5173",
  // Railway's production environment counts even if NODE_ENV was never set, so dev-only sign-ins and codes stay off there.
  isProd: process.env.NODE_ENV === "production" || process.env.RAILWAY_ENVIRONMENT_NAME === "production",

  // Seconds between an open app's "anything new?" (lib/pulse.ts). Raise it to spend less; nothing else changes.
  pulseEvery: Math.min(120, Math.max(3, Number(process.env.PULSE_EVERY ?? 6) || 6)),

  // Must-update (lib/appVersion.ts): older apps are asked to update once the App Store has a newer version.
  forceStoreUpdate: (process.env.FORCE_STORE_UPDATE ?? "on").toLowerCase() !== "off",
  forceUpdateGraceMin: Math.max(0, Number(process.env.FORCE_UPDATE_GRACE_MIN ?? 30) || 0),
  minAppVersion: process.env.MIN_APP_VERSION ?? "",
  appStoreCountry: (process.env.APP_STORE_COUNTRY ?? "sg").toLowerCase(),

  resendApiKey: process.env.RESEND_API_KEY ?? "",
  otpFromEmail: process.env.OTP_FROM_EMAIL ?? "Chili <onboarding@resend.dev>",

  anthropicApiKey: process.env.ANTHROPIC_API_KEY ?? "",
  anthropicModel: process.env.ANTHROPIC_MODEL ?? "claude-haiku-4-5-20251001",

  // Ask Chili has its own key, so adding it doesn't switch on the old web concierge, and its own monthly stop.
  askAiKey: process.env.ASK_AI_KEY ?? "",
  askAiModel: process.env.ASK_AI_MODEL ?? "claude-haiku-5-5",
  askMonthlyUsd: Math.min(5, Math.max(0, Number(process.env.ASK_MONTHLY_USD ?? 5) || 0)),

  uploadDir: process.env.UPLOAD_DIR ?? path.resolve(__dirname, "../../uploads"),
  publicMediaBase: (process.env.PUBLIC_MEDIA_BASE ?? "").replace(/\/$/, ""),

  // Native sign-in: audiences the identity tokens must be issued for.
  // Sign in with Apple key (Developer account > Keys, "Sign in with Apple" ticked). Used to revoke Apple's link
  // to Chili when someone deletes their account (App Store rule 5.1.1(v)).
  appleSigninKeyId: process.env.APPLE_SIGNIN_KEY_ID ?? "",
  appleSigninPrivateKey: (process.env.APPLE_SIGNIN_PRIVATE_KEY ?? "").replace(/\\n/g, "\n"),
  appleTeamId: process.env.APPLE_TEAM_ID ?? "6KVBPSZ3WS",
  appleBundleIds: (process.env.APPLE_BUNDLE_IDS ?? "com.adityavaidya.chili").split(",").map((s) => s.trim()).filter(Boolean),
  googleClientIds: (process.env.GOOGLE_IOS_CLIENT_IDS ?? "").split(",").map((s) => s.trim()).filter(Boolean),
  // Cloudflare R2 (S3-compatible) for visit photos tied to the account.
  r2AccountId: process.env.R2_ACCOUNT_ID ?? "",
  r2AccessKeyId: process.env.R2_ACCESS_KEY_ID ?? "",
  r2SecretAccessKey: process.env.R2_SECRET_ACCESS_KEY ?? "",
  r2Bucket: process.env.R2_BUCKET ?? "chili-photos",
  // Google Places (New) for venue photos. Only the photo itself is billed; the daily cap keeps it predictable.
  googlePlacesKey: process.env.GOOGLE_PLACES_KEY ?? "",
  // Google venue photos stay inside Google's free 1,000 a month: 32 a day is at most 992 in a 31-day month. Boss
  // (12 Dec 2026) chose free only, so this is a ceiling: GOOGLE_PHOTOS_DAILY_CAP in Railway can lower it, not raise it.
  googlePhotosDailyCap: Math.min(Number(process.env.GOOGLE_PHOTOS_DAILY_CAP ?? 32) || 32, 32),
  // Backup receipt reader (Gemini, paid tier). Only used when the phone's own read fails its checks.
  // Gemini is OFF unless GEMINI_ON=1, even with a key set: Boss keeps Chili free to run (12 Dec 2026: "I'm not
  // going to be paying for Gemini"). Off, every AI feature falls back: picks are ordered by rules alone, the food
  // press is read by matching names we already know, and the AI-only extras (What people are saying, Instagram
  // picks, the receipt backup reader) say they're off. /me sends ai: false so the app hides them.
  geminiApiKey: process.env.GEMINI_ON === "1" ? (process.env.GEMINI_API_KEY ?? "") : "",
  // Gemini 2.5 models are closed to projects that hadn't used them before (ours is new), so they 404.
  receiptAiModel: process.env.RECEIPT_AI_MODEL ?? "gemini-3.5-flash-lite",
  receiptAiDailyCap: Number(process.env.RECEIPT_AI_DAILY_CAP ?? 100),
  // Smart picks: Gemini tagging calls a day, and Google rating checks a day (Text Search Enterprise; ~1,000 free a month).
  recsAiDailyCap: Number(process.env.RECS_AI_DAILY_CAP ?? 300),
  googleRatingsDailyCap: Number(process.env.GOOGLE_RATINGS_DAILY_CAP ?? 30),
  // City guides' share of those: three searches a guide (restaurants, cafés, bars), so guides can't use up everyone's picks.
  googlePlanDailyCap: Number(process.env.GOOGLE_PLAN_DAILY_CAP ?? 12),
  // One person's share of those a day, so a few heavy users can't leave everyone else's picks without ratings.
  googleRatingsPerUser: Number(process.env.GOOGLE_RATINGS_PER_USER ?? 10),
  // "What food creators on Instagram are recommending", found through Google Search (Gemini grounding): one search per
  // Recommend me session, shown only to the person who asked and never stored. About 150 a day stays in the free tier.
  instaDailyCap: Number(process.env.INSTA_DAILY_CAP ?? 150),
  instaPerUser: Number(process.env.INSTA_PER_USER ?? 6),
  // A last look by Gemini Flash-Lite at the best eight against your profile: one small call per pick, capped a day.
  recsRerankDailyCap: Number(process.env.RECS_RERANK_DAILY_CAP ?? 300),
  // "Talked about": Gemini reads new food press/blog article titles once a week per city (a few calls a week).
  buzzAiDailyCap: Number(process.env.BUZZ_AI_DAILY_CAP ?? 40),
  buzzFeedsJson: process.env.BUZZ_FEEDS_JSON ?? "",
  // "What people are saying": a live Google-grounded Gemini summary, shown only to the person who asked, never stored.
  // Gemini 2.5 Flash/Flash-Lite share 1,500 grounded requests a day free, so the defaults stay inside that.
  wordAiModel: process.env.WORD_AI_MODEL ?? "gemini-3.8-flash",
  wordAiDailyCap: Number(process.env.WORD_AI_DAILY_CAP ?? 400),
  wordPerPersonDaily: Number(process.env.WORD_PER_PERSON_DAILY ?? 6),
  // Phone numbers checked by text (Firebase Phone Auth on the Google Cloud project). Each check sends one SMS:
  // the first 10 a day are free, then about US$0.01-0.09 each, so this daily allowance is the spending cap.
  firebaseProjectId: process.env.FIREBASE_PROJECT_ID ?? "chili-516914",
  phoneVerifyDailyCap: Number(process.env.PHONE_VERIFY_DAILY_CAP ?? 15),
  // Instant friend alerts (Apple push, lib/push.ts). An APNs key from Developer account > Keys, with "Apple Push
  // Notifications service" ticked: APNS_KEY_ID is its Key ID, APNS_KEY the whole text of its .p8 file. Unset: no push,
  // and phones fall back to their own background check.
  apnsKeyId: (process.env.APNS_KEY_ID ?? "").trim(),
  apnsKey: process.env.APNS_KEY ?? "",
  apnsTopic: process.env.APNS_TOPIC ?? "com.adityavaidya.chili",
  // Apple Wallet "Chili card". A Pass Type ID certificate (.p12, base64) from the Apple Developer account.
  passTypeId: process.env.PASS_TYPE_ID ?? "pass.com.adityavaidya.chili",
  passTeamId: process.env.PASS_TEAM_ID ?? "6KVBPSZ3WS",
  passCertP12: process.env.PASS_CERT_P12 ?? "",
  passCertPassword: process.env.PASS_CERT_PASSWORD ?? "",
  // Web app only: Google Text Search behind /api/places, and Claude behind /api/concierge. Signed-in people only,
  // and a hard cap per day for everyone together.
  placesSearchDailyCap: Number(process.env.PLACES_SEARCH_DAILY_CAP ?? 300),
  conciergeDailyCap: Number(process.env.CONCIERGE_DAILY_CAP ?? 200),
  // People whose Change cover pick is locked in for everyone (comma-separated sign-in emails).
  // App Stores (Apple's three letters) with no chats: Boss, 30 Dec 2026, the UK for now. CHATS_CLOSED_IN in Railway replaces it; "none" opens all.
  chatsClosedIn: (process.env.CHATS_CLOSED_IN ?? "GBR").split(",").map((s) => s.trim().toUpperCase()).filter(Boolean),
  adminEmails: (process.env.ADMIN_EMAILS ?? "").split(",").map((s) => s.trim().toLowerCase()).filter(Boolean),
  // How often the app shows its own ask (Pro, or a rating) as it opens: 1 every opening, 3 every third, 0 never.
  proAskEvery: proAskEvery(process.env.PRO_ASK_EVERY),
  // The app may show photos from places' own websites, with whose they are beside them. Only SITE_PHOTOS=1 turns them on.
  /** Following and public accounts (lib/follows.ts). FOLLOWS_OFF=1 closes every account to anyone but friends at once, and the app hides it. */
  follows: (process.env.FOLLOWS_OFF ?? "").trim() !== "1",
  /** Sharing your three with friends at the end of setup (lib/three.ts). SHARE_THREE_OFF=1 drops the step and turns those links into plain invites. */
  shareThree: (process.env.SHARE_THREE_OFF ?? "").trim() !== "1",
  sitePhotos: (process.env.SITE_PHOTOS ?? "").trim() === "1",
  // Never in these countries, whatever SITE_PHOTOS says: SITE_PHOTOS_NOT_IN="AE,DE".
  sitePhotosNotIn: (process.env.SITE_PHOTOS_NOT_IN ?? "").toUpperCase().split(",").map((s) => s.trim()).filter((s) => /^[A-Z]{2}$/.test(s)),
  // The Pro card on Home: PRO_BANNER=0 hides it, PRO_BANNER_LINES changes its words (lib/proBanner.ts).
  proBanner: proBannerFrom(process.env.PRO_BANNER, process.env.PRO_BANNER_LINES),
  /** What the apps are told at /native/switches. A name a phone doesn't know changes nothing there. Set on the switches page. */
  appSwitches: { booking: true, chats: true, pastPlaces: true, trips: true, pickForMe: true, siteDishes: false },
  // Where a new report about a post or a person is emailed (falls back to ADMIN_EMAILS). Needs RESEND_API_KEY.
  reportsEmail: (process.env.REPORTS_EMAIL ?? "").trim(),
  // Where people write to us: the Support, Privacy and Press pages, and the reply address on ban and removal emails.
  // Only ever set in Railway. It's a person's own address, and this repository is public.
  supportEmail: (process.env.SUPPORT_EMAIL ?? "").trim(),
  // Public web page that opens invite links (and hosts privacy/support pages).
  publicWebBase: (process.env.PUBLIC_WEB_BASE || (process.env.RAILWAY_PUBLIC_DOMAIN ? `https://${process.env.RAILWAY_PUBLIC_DOMAIN}` : "") || process.env.PUBLIC_MEDIA_BASE || "https://yournextspot.netlify.app").replace(/\/$/, ""),
};

export const hasEmail = Boolean(env.resendApiKey);
/** Resend's shared sender (onboarding@resend.dev) only reaches the Resend account's own inbox: fine for notes to Chili's
 * editors, no good for sign-in codes. Those need OTP_FROM_EMAIL on a domain of ours. */
export const canEmailAnyone = hasEmail && !env.otpFromEmail.includes("@resend.dev");
export const hasClaude = Boolean(env.anthropicApiKey);
export const hasR2 = Boolean(env.r2AccountId && env.r2AccessKeyId && env.r2SecretAccessKey);
