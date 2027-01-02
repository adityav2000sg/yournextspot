import { googlePlaces } from "./lib/googlePlaces.js";
import express from "express";
import cors from "cors";
import cookieParser from "cookie-parser";
import path from "node:path";
import { fileURLToPath } from "node:url";
import fs from "node:fs";
import { tooFast, tooManyPieces } from "./lib/pace.js";
import { env, hasClaude, hasEmail, secretLooks } from "./env.js";
import { prisma } from "./prisma.js";
import { liveAuth, requireAuth, type AuthPayload } from "./lib/auth.js";
import { spend } from "./lib/gemini.js";
import { spotsRouter } from "./routes/spots.js";
import { authRouter } from "./routes/auth.js";
import { conciergeRouter } from "./routes/concierge.js";
import { lockersRouter } from "./routes/lockers.js";
import { photosRouter } from "./routes/photos.js";
import { reportsRouter } from "./routes/reports.js";
import { nativeRouter } from "./routes/native.js";
import { placeFindRouter } from "./routes/placeFind.js";
import { adminRouter } from "./routes/admin.js";
import { editionsRouter } from "./routes/editions.js";
import { cloudPhotosRouter } from "./routes/cloudPhotos.js";
import { outingsRouter } from "./routes/outings.js";
import { tabPages, tabRouter } from "./routes/tab.js";
import { boardsRouter } from "./routes/boards.js";
import { placePhotosRouter } from "./routes/placePhotos.js";
import { mapkitRouter } from "./routes/mapkit.js";
import { receiptReadRouter } from "./routes/receiptRead.js";
import { phoneRouter } from "./routes/phone.js";
import { walletPassRouter } from "./routes/walletPass.js";
import { recsRouter } from "./routes/recs.js";
import { askCheck, runAskCheck } from "./askCheck/index.js";
import { runTripCheck, tripCheck } from "./askCheck/trip.js";
import { askRouter } from "./routes/ask.js";
import { startBuzzRefresh } from "./lib/buzzJob.js";
import { friendMatchesRouter } from "./routes/friendMatches.js";
import { ensureDemoFriend } from "./lib/demoFriend.js";
import { pagesRouter } from "./routes/pages.js";
import { typePageRouter } from "./routes/typePage.js";
import { eatPageRouter } from "./routes/eatPage.js";
import { beardPageRouter } from "./routes/beardPage.js";
import { growthRouter } from "./routes/growth.js";
import { proRouter } from "./routes/pro.js";
import { visitsSocialRouter } from "./routes/visitsSocial.js";
import { crewsRouter } from "./routes/crews.js";
import { chatsRouter } from "./routes/chats.js";
import { discoverRouter } from "./routes/discover.js";
import { cityGuidesApi, cityGuidesPages } from "./routes/cityGuides.js";
import { tripsRouter } from "./routes/trips.js";
import { keptRouter } from "./routes/kept.js";
import { publicApiRouter, publicPagesRouter } from "./routes/publicPages.js";
import { pressRouter } from "./routes/pressPage.js";
import { creatorsRouter } from "./routes/creatorsPage.js";
import { startDigest } from "./lib/digest.js";
import { startFriendNews } from "./lib/friendNews.js";
import { startLedTo } from "./lib/ledTo.js";
import { startBackups } from "./lib/backup.js";
import { startRestoreDrill } from "./lib/restoreDrill.js";
import { startMoments } from "./lib/seasonal.js";
import { startDailyNumbers } from "./lib/dailyNumbers.js";
import { startReportReminder } from "./lib/editors.js";
import { hasPush } from "./lib/push.js";
import { startShowdownStore } from "./lib/showdownStore.js";
import { showdownRouter } from "./routes/showdown.js";
import { peopleRouter } from "./routes/people.js";
import { followsRouter } from "./routes/follows.js";
import { catchAsyncErrors, finalErrorHandler } from "./lib/asyncErrors.js";
import { refusalsInTheirLanguage } from "./lib/refusalText.js";
import { primeAppVersion } from "./lib/appVersion.js";
import { startRateStore } from "./lib/rateStore.js";
import { startInbox } from "./lib/instagram.js";
import { instagramApi, instagramHook } from "./routes/instagram.js";
import { linkPlacesRouter } from "./routes/linkPlaces.js";
import { siteRouter } from "./routes/sitePage.js";
import { switchesApi, switchesPage } from "./routes/switches.js";
import { startSwitches } from "./lib/switches.js";
import { startGrowthSnapshots } from "./lib/growth.js";

// A stray rejected promise is logged, not fatal: one bad request mustn't take the server down for everyone.
process.on("unhandledRejection", (reason) => {
  console.error("Unhandled promise rejection:", reason);
});
// A synchronous throw outside any request leaves the process in an unknown state: log it, then let Railway restart us.
process.on("uncaughtException", (err) => {
  console.error("Uncaught exception:", err);
  process.exit(1);
});

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const app = express();

app.set("trust proxy", 1);
app.disable("x-powered-by");
// Basic browser hardening for the public pages; harmless for the app's JSON calls.
app.use((_req, res, next) => {
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "strict-origin-when-cross-origin");
  res.setHeader("X-Frame-Options", "DENY");
  next();
});
app.use("/api", tooFast);
app.use(express.json({ limit: "6mb",
  // Characters Postgres can't store (an empty byte or half an emoji, in something pasted): one in a note was refused on
  // every try, and the app saves in order, so nothing after it was backed up either.
  reviver: (_key: string, v: unknown) => (typeof v === "string" ? v.replaceAll("\0", "").replace(/\p{Surrogate}/gu, "\uFFFD") : v),
  // Meta signs the exact bytes it sends, so those are kept for that one address (lib/instagram.ts).
  verify: (req, _res, buf) => { if (req.url?.startsWith("/api/instagram/webhook")) (req as typeof req & { raw?: Buffer }).raw = buf; } }));
app.use(tooManyPieces);
app.use(cookieParser());
app.use(
  cors({
    origin: env.clientOrigin.split(",").map((s) => s.trim()),
    credentials: true,
  })
);

fs.mkdirSync(env.uploadDir, { recursive: true });
app.get("/media/:fileName", async (req, res) => {
  const fileName = path.basename(req.params.fileName);
  if (fileName !== req.params.fileName || !/^[a-f0-9-]+\.(?:jpg|png|webp)$/i.test(fileName)) {
    return res.status(404).end();
  }
  const photo = await prisma.spotPhoto.findFirst({
    where: { imageUrl: { endsWith: `/media/${fileName}` } },
  });
  if (!photo) return res.status(404).end();

  const auth = await liveAuth(req);
  const isPublic = photo.visibility === "public" && photo.status === "approved";
  if (!isPublic && photo.userId !== auth?.userId) return res.status(404).end();

  res.setHeader("Cache-Control", isPublic && env.isProd ? "public, max-age=604800, immutable" : "private, no-store");
  res.sendFile(path.join(env.uploadDir, fileName));
});

// ---- API ----
const api = express.Router();
api.get("/health", (_req, res) =>
  res.json({ ok: true, claude: hasClaude, email: hasEmail, push: hasPush })
);
// How well the Ask Chili model does on our own made-up questions. No one's data, so anyone may read it.
api.get("/ask-check", (_req, res) => res.set("Cache-Control", "no-store").json(askCheck()));
api.get("/trip-check", (_req, res) => res.set("Cache-Control", "no-store").json(tripCheck()));
// Google Text Search is billed per call: signed-in people only, and a daily cap for everyone together.
api.get("/places", requireAuth, async (req, res) => {
  if (process.env.GOOGLE_PLACES_API_KEY && !(await spend("places-search", env.placesSearchDailyCap))) {
    return res.status(429).set("Cache-Control", "private, no-store").json({ error: "Search has hit today's limit. Try again tomorrow." });
  }
  const userId = (req as typeof req & { auth: AuthPayload }).auth.userId;
  const result = await googlePlaces(new URL(req.originalUrl, "http://localhost").searchParams, `user:${userId}`);
  res.status(result.status).set("Cache-Control", "private, no-store").type("json").send(await result.text());
});
api.use("/native", refusalsInTheirLanguage);
api.use("/native/showdown", showdownRouter);
api.use("/native", friendMatchesRouter);
api.use("/native", nativeRouter);
api.use("/native", adminRouter);
api.use("/native", editionsRouter);
api.use("/native", cloudPhotosRouter);
api.use("/native", outingsRouter);
api.use("/native", tabRouter);
api.use("/native", boardsRouter);
api.use("/native", placePhotosRouter);
api.use("/native", switchesApi);
api.use("/native", mapkitRouter);
api.use("/native", placeFindRouter);
api.use("/native", receiptReadRouter);
api.use("/native", phoneRouter);
api.use("/native", walletPassRouter);
api.use("/native", recsRouter);
api.use("/native", askRouter);
api.use("/native", growthRouter);
api.use("/native", proRouter);
api.use("/native", visitsSocialRouter);
api.use("/native", peopleRouter);
api.use("/native", followsRouter);
api.use("/native", crewsRouter);
api.use("/native", chatsRouter);
api.use("/native", discoverRouter);
api.use("/native", publicApiRouter);
api.use("/native", instagramApi);
api.use("/native", linkPlacesRouter);
api.use("/", instagramHook);
api.use("/native", cityGuidesApi);
api.use("/native/me", tripsRouter);
api.use("/native/me", keptRouter);
api.use("/auth", authRouter);
api.use("/concierge", conciergeRouter);
api.use("/", reportsRouter);
api.use("/", photosRouter);
api.use("/", lockersRouter);
api.use("/", spotsRouter);
app.use("/api", api);
app.use("/", siteRouter);
app.use("/", pagesRouter);
app.use("/", switchesPage);
app.use("/", tabPages);
app.use("/", typePageRouter);
app.use("/", eatPageRouter);
app.use("/", beardPageRouter);
app.use("/", publicPagesRouter);
app.use("/", cityGuidesPages);
app.use("/", pressRouter);
app.use("/", creatorsRouter);

// ---- Static client (production) ----
// In the built image, client/dist sits next to server/dist.
const clientDist = path.resolve(__dirname, "../../client/dist");
if (fs.existsSync(clientDist)) {
  app.use(express.static(clientDist));
  app.get("*", (_req, res) => {
    res.sendFile(path.join(clientDist, "index.html"));
  });
}

// Every async handler above now sends its errors to finalErrorHandler instead of crashing the process.
catchAsyncErrors(app);
app.use(finalErrorHandler);

// Before anyone is answered, so a deploy never brings back what was switched off on the page.
await startSwitches();

ensureDemoFriend().catch((e) => console.error("Demo friend setup failed:", e));
startBuzzRefresh();
startRateStore().catch((e) => console.error("Rate store failed:", e));
startGrowthSnapshots();
startDigest();
startLedTo();
startFriendNews();
startBackups();
startRestoreDrill();
startMoments();
startInbox();
startDailyNumbers();
startReportReminder();
startShowdownStore().catch((e) => console.error("Showdown store failed:", e));
// Must-update: know the App Store version before the first /me.
primeAppVersion().catch(() => {});

if (env.isProd) {
  const looks = secretLooks(env.jwtSecret);
  if (looks === "fine") console.log("  Sign-in secret: fine");
  else console.error(`\n  !! Sign-in secret: ${looks}. Set a long random JWT_SECRET in Railway.\n`);
}

app.listen(env.port, () => {
  console.log(`\n  YourNextSpot API ready on http://localhost:${env.port}`);
  console.log(`  Claude concierge: ${hasClaude ? "live" : "local fallback"}`);
  console.log(`  Email OTP: ${hasEmail ? "live (Resend)" : "console (dev)"}\n`);
  // Tests start the server too: only the real one spends money on this.
  if (process.env.NODE_ENV === "production" || process.env.RAILWAY_ENVIRONMENT) setTimeout(() => void runAskCheck().then(() => runTripCheck()).catch((e) => console.warn(`ask check: ${(e as Error).name}`)), 20_000);
});
