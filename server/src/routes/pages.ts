import { Router } from "express";
import { prisma } from "../prisma.js";

/** Plain public pages the App Store needs (privacy, support) plus the invite-link landing page. */
export const pagesRouter = Router();

const SUPPORT_EMAIL = process.env.SUPPORT_EMAIL ?? "hello@yournextspot.app";

const APP_STORE_ID = "6843389615";
const APP_STORE_URL = `https://apps.apple.com/app/id${APP_STORE_ID}`;

function esc(s: string) {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
}

function page(title: string, body: string, head = "") {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title} · Chili</title>${head}
<style>
  body{margin:0;background:#FFF5EA;color:#1E1A16;font:17px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
  main{max-width:680px;margin:0 auto;padding:48px 22px 80px}
  h1{font-size:34px;line-height:1.1;margin:0 0 8px} h2{font-size:21px;margin:32px 0 6px}
  a{color:#C21E2B} .muted{color:#6b625a} .btn{display:inline-block;background:#C21E2B;color:#fff;
  padding:15px 22px;border-radius:14px;text-decoration:none;font-weight:600;margin-top:18px}
</style></head><body><main>${body}</main></body></html>`;
}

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
<p>Your precise location is used on your device to find places near you and is not stored by us. Calendar events and photo metadata used by the "From calendar" and "From a photo" shortcuts are read on your device only.</p>
<h2>Who can see your visits</h2>
<p>Only friends you've accepted, and only if "Let friends see my visits" is on. You can turn it off at any time in your profile. Nobody else can see your log.</p>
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

/** Invite links get a rich preview in WhatsApp, iMessage and Instagram: the inviter's name, how many spots
 * they've logged, and a branded picture. Opening it on an iPhone offers the app through Apple's banner. */
pagesRouter.get("/invite/:code", async (req, res) => {
  const code = req.params.code.replace(/[^A-Za-z0-9]/g, "").slice(0, 12).toUpperCase();
  let name: string | null = null;
  let spots = 0;
  let cities = 0;
  try {
    const u = await prisma.user.findUnique({ where: { inviteCode: code }, select: { id: true, displayName: true } });
    if (u) {
      name = u.displayName?.trim().split(/\s+/)[0] || null;
      const vs = await prisma.visitEntry.findMany({
        where: { userId: u.id },
        select: { googlePlaceId: true, applePlaceId: true, clientKey: true, spotId: true, city: true },
      });
      spots = new Set(vs.map((v) => v.googlePlaceId ?? v.applePlaceId ?? v.spotId ?? v.clientKey)).size;
      cities = new Set(vs.map((v) => v.city).filter(Boolean)).size;
    }
  } catch {
    // A preview without the name is still a preview.
  }
  const who = name ? esc(name) : "A friend";
  const title = name ? `${who} invited you to Chili` : "You're invited to Chili";
  const tally = spots >= 3
    ? `${who} has rated ${spots} spots${cities > 1 ? ` across ${cities} cities` : ""}. `
    : "";
  const desc = `${tally}Rate every restaurant, café and bar you go to, and swap favourites with friends.`;
  const base = `${req.protocol}://${req.get("host")}`;
  const url = `${base}/invite/${code}`;
  const head = `
<meta name="description" content="${desc}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Chili">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${desc}">
<meta property="og:url" content="${url}">
<meta property="og:image" content="${base}/invite-og.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=yournextspot://invite/${code}">`;
  res.type("html").send(page(title, `
<h1>${title}</h1>
<p>${tally}${name ? "They want" : "Someone wants"} to swap spots with you: where they've eaten, what they'd go back for, and what's on their hit list.</p>
<a class="btn" href="yournextspot://invite/${code}">Open in Chili</a>
<a class="btn" style="background:#1E1A16;margin-left:8px" href="${APP_STORE_URL}">Get the app</a>
<p class="muted" style="margin-top:22px">Already got it? Tap Open in Chili and you're friends. New to Chili? Get it, then tap this link again. Your invite code is <b>${code}</b>.</p>`, head));
});

pagesRouter.get("/showdown/:code", (req, res) => {
  const code = req.params.code.replace(/[^A-Za-z0-9]/g, "").slice(0, 6).toUpperCase();
  res.type("html").send(page("Showdown", `
<h1>Where are we eating?</h1>
<p>You've been pulled into a Chili Showdown. Swipe on the spots, vote in the face-offs, and the group lands on a winner in about two minutes.</p>
<a class="btn" href="yournextspot://showdown/${code}">Join the game</a>
<p class="muted" style="margin-top:22px">Don't have Chili yet? Get it from the App Store, then tap this link again. Your game code is <b>${code}</b>.</p>`));
});
