import { Router } from "express";
import path from "node:path";
import fs from "node:fs";
import { fileURLToPath } from "node:url";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { slidingWindow } from "../lib/rateLimit.js";

/** Plain public pages the App Store needs (privacy, support) plus the invite-link landing page. */
export const pagesRouter = Router();

const SUPPORT_EMAIL = process.env.SUPPORT_EMAIL ?? "hello@yournextspot.app";

// Chili on the App Store. Override with APP_STORE_ID if the listing ever changes.
const APP_STORE_ID = process.env.APP_STORE_ID ?? "6843389615";
const APP_STORE_URL = `https://apps.apple.com/app/id${APP_STORE_ID}`;
const storeButton = `<a class="btn ghost" href="${APP_STORE_URL}">Get Chili on the App Store</a>`;

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

function page(title: string, body: string, meta = "") {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title} · Chili</title>${meta}
<style>
  body{margin:0;background:#FFF5EA;color:#1E1A16;font:17px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
  main{max-width:680px;margin:0 auto;padding:48px 22px 80px}
  h1{font-size:34px;line-height:1.1;margin:0 0 8px} h2{font-size:21px;margin:32px 0 6px}
  a{color:#8E0F1E} .muted{color:#6b625a} .btn{display:inline-block;background:#8E0F1E;color:#fff;
  padding:15px 22px;border-radius:14px;text-decoration:none;font-weight:600;margin-top:18px}
  .btn.ghost{background:transparent;color:#8E0F1E;box-shadow:inset 0 0 0 2px #8E0F1E;margin-left:8px}
</style></head><body><main>${body}</main></body></html>`;
}

/**
 * Universal links: lets https invite and Showdown links open straight in the app (once the app ships with
 * the Associated Domains entitlement for this host). Until then nothing reads it, and the pages below
 * still work with their "Open in the app" buttons.
 */
pagesRouter.get("/.well-known/apple-app-site-association", (_req, res) => {
  res.type("application/json").set("Cache-Control", "public, max-age=3600").send({
    applinks: {
      details: [
        {
          appIDs: [...new Set([...env.appleBundleIds, "com.adityavaidya.chili"])].map((b) => `${env.appleTeamId}.${b}`),
          components: [{ "/": "/invite/*" }, { "/": "/showdown/*" }],
        },
      ],
    },
  });
});

pagesRouter.get("/privacy", (_req, res) => {
  res.type("html").send(page("Privacy policy", `
<h1>Privacy policy</h1><p class="muted">Last updated 6 December 2026</p>
<p>Chili is a personal log of the restaurants, cafés and bars you visit. This page explains what we keep and why.</p>
<h2>What we store on our servers</h2>
<p>Your account (your name, your email address from Apple or Google, and an account ID), the places you log and what you note about them (date, verdict, ranking, time of day, vibe, notes and the first names of who you went with), the photos you add to your visits, your lists, your friends and the people you've blocked, and any reports you send.</p>
<h2>Your photos</h2>
<p>Photos you add to a visit are backed up to your account so they follow you to a new phone. They're stored privately with Cloudflare R2 and only you can see them. Friends don't see your visit photos unless you choose to share them. Your profile photo is visible to you and your friends.</p>
<h2>Receipts</h2>
<p>When you snap a receipt, your phone reads it on the device. Only if it can't read it clearly do we send that one photo to Google's Gemini service to read the items and total. Google processes it under its paid terms, which don't use it to train its models, and we don't keep the photo. Just the items and amounts you save are stored with your visit.</p>
<h2>What never leaves your phone</h2>
<p>Your precise location is used on your device to find places near you and is not stored by us. If you turn on walk-past nudges, your phone watches for the places on your hit list itself; your location isn't sent to us. When you arrive in a new city, only the city's name is sent, to find your friends' favourites there. Calendar events and photo metadata used by the "From calendar" and "From a photo" shortcuts are read on your device only.</p>
<h2>Finding friends from your contacts</h2>
<p>Only if you tap Find friends from contacts and allow access. Your phone turns each email address and phone number in your contacts into a one-way code (a SHA-256 hash) and sends just those codes, to see who is already on Chili. Names, numbers and addresses themselves never leave your phone, and we don't keep the codes. Nobody is added or messaged without you choosing to.</p>
<h2>Your phone number</h2>
<p>Optional. If you turn on "Let friends find me by phone", we text your number a code through Google Firebase to check it's yours. We then keep only a one-way code (SHA-256 hash) of the number, never the number itself, so friends who have you in their contacts can find you. Turn it off in your profile at any time and the code is deleted.</p>
<h2>Who can see your visits</h2>
<p>Only friends you've accepted, and only if "Let friends see my visits" is on. You can turn it off at any time in your profile. Nobody else can see your log.</p>
<p>With that setting on, Chili can also tell a friend when you've both saved the same place or both been there, and show your favourites in a city when a friend travels there. Turning it off stops all of this.</p>
<h2>Services we use</h2>
<p>Sign in with Apple and Google Sign-In to sign you in. Apple Maps to search for places, Google Places for photos of venues (we send Google the place name and location, never anything about you), and Google Gemini to read receipts the phone couldn't. OpenStreetMap data to count how many places a city has. Our servers are hosted on Railway, and visit photos are stored with Cloudflare R2.</p>
<h2>What we don't do</h2>
<p>We don't sell your data, show ads, or track you across other apps or websites.</p>
<h2>Deleting your data</h2>
<p>Delete your account from Profile in the app. Everything we store about you, photos included, is removed straight away.</p>
<h2>Contact</h2><p><a href="mailto:${SUPPORT_EMAIL}">${SUPPORT_EMAIL}</a></p>`));
});

pagesRouter.get("/support", (_req, res) => {
  res.type("html").send(page("Support", `
<h1>Support</h1>
<p>Stuck, found a bug, or want to report someone? Email <a href="mailto:${SUPPORT_EMAIL}">${SUPPORT_EMAIL}</a> and we'll reply within two working days.</p>
<h2>Common questions</h2>
<p><b>Where are my photos?</b> On your phone and backed up to your account, so they come back when you sign in on a new phone. Only you can see them.</p>
<p><b>How do I add a friend?</b> Friends tab, then Invite. Send the link. When they open it, you're friends.</p>
<p><b>How do I report or block someone?</b> Press and hold their post in the Friends feed, then choose Report or Block. Manage blocked people in Profile.</p>
<p><b>How do I delete my account?</b> Profile, then Delete account. It's immediate and permanent.</p>
<p><a href="/privacy">Privacy policy</a></p>`));
});

// The picture WhatsApp, iMessage and others show under an invite link.
const ogInvite = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/og-invite.png");
pagesRouter.get("/og/invite.png", (_req, res) => {
  if (!fs.existsSync(ogInvite)) return res.status(404).end();
  res.set("Cache-Control", "public, max-age=86400").sendFile(ogInvite);
});

// Wrong codes per IP. The page names whoever owns a code, so without this it would be a free way to find working
// codes. Link previews (WhatsApp, iMessage) only open real codes, so they never count.
const pageMisses = slidingWindow(30, 3_600_000);

pagesRouter.get("/invite/:code", async (req, res) => {
  const code = req.params.code.replace(/[^A-Za-z0-9]/g, "").slice(0, 14).toUpperCase();
  const ip = req.ip || "unknown";
  // Name the friend who sent it, and how much they've logged, so the link preview feels personal.
  const inviter = pageMisses.allowed(ip)
    ? await prisma.user.findFirst({ where: { OR: [{ friendCode: code }, { inviteCode: code }] }, select: { id: true, displayName: true } }).catch(() => null)
    : null;
  if (!inviter) pageMisses.hit(ip);
  const first = inviter?.displayName?.trim().split(/\s+/)[0];
  const spots = inviter ? await prisma.visitEntry.count({ where: { userId: inviter.id } }).catch(() => 0) : 0;
  const who = first ? esc(first) : "A friend";
  const title = first ? `${who} invited you to Chili` : "You're invited to Chili";
  const desc = spots > 1
    ? `${who} has logged ${spots} spots. Swap restaurants, cafés and bars, and see where they'd go back.`
    : "Log every restaurant, café and bar you love, and swap spots with friends.";
  const base = `${req.protocol === "http" && req.get("x-forwarded-proto") !== "https" ? "http" : "https"}://${req.get("host")}`;
  const meta = `
<meta property="og:title" content="${title}">
<meta property="og:description" content="${desc}">
<meta property="og:image" content="${base}/og/invite.png">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:type" content="website"><meta property="og:url" content="${base}/invite/${code}">
<meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=yournextspot://invite/${code}">`;
  res.type("html").send(page(title, `
<h1>${title}</h1>
<p>${desc}</p>
<a class="btn" href="yournextspot://invite/${code}">Open in the app</a>${storeButton}
<p class="muted" style="margin-top:22px">New to Chili? Get it from the App Store, then tap this link again, or type the code <b>${code}</b> in Friends.</p>`, meta));
});

pagesRouter.get("/showdown/:code", (req, res) => {
  const code = req.params.code.replace(/[^A-Za-z0-9]/g, "").slice(0, 6).toUpperCase();
  res.type("html").send(page("Showdown", `
<h1>Where are we eating?</h1>
<p>You've been pulled into a Chili Showdown. Swipe on the spots, vote in the face-offs, and the group lands on a winner in about two minutes.</p>
<a class="btn" href="yournextspot://showdown/${code}">Join the game</a>${storeButton}
<p class="muted" style="margin-top:22px">Don't have Chili yet? Get it from the App Store, then tap this link again. Your game code is <b>${code}</b>.</p>`, `<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=yournextspot://showdown/${code}">`));
});
