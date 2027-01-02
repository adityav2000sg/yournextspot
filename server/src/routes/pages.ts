import { inboxOn } from "../lib/instagram.js";
import { NOT_REPORTED } from "../lib/moderation.js";
import { Router } from "express";
import path from "node:path";
import QRCode from "qrcode";
import fs from "node:fs";
import { fileURLToPath } from "node:url";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { bestPlaces, latestFirst, saidSelect } from "../lib/friendStats.js";
import { cleanInviteCode, findInviter, firstNameOf, inviteMisses } from "../lib/inviteLookup.js";
import { crewLinkPeek } from "./crews.js";
import { crewToken } from "../lib/crewLinks.js";
import { CARD_COLOURS } from "../lib/cardColours.js";
import { CARD_2 } from "../lib/cardColours2.js";
import { drawable, threeCity, threeLine, threeOf, threePicture, threeTitle, THREE_LOOK } from "../lib/three.js";
import { guestLinkExpired, guestsBesides, shares, type Bill } from "../lib/outings.js";
import { debtsOf, nameKey, shareKey, showMoney, toCents, userKey } from "../lib/tab.js";
import { APPLE_LICENCE, TERMS_UPDATED, termsBody, termsFrom } from "../lib/terms.js";

/** Plain public pages the App Store needs (privacy, support) plus the invite-link landing page. */
export const pagesRouter = Router();

/** Where to write to us. With no address set, Chili's Instagram, which we do own. */
export const writeTo = (email = env.supportEmail) =>
  email ? `<a class="inline" href="mailto:${esc(email)}">${esc(email)}</a>` : `<a class="inline" href="https://www.instagram.com/chili.app/">@chili.app on Instagram</a>`;

// Chili on the App Store. Override with APP_STORE_ID if the listing ever changes.
export const APP_STORE_ID = process.env.APP_STORE_ID ?? "6843389615";
const APP_STORE_URL = `https://apps.apple.com/app/id${APP_STORE_ID}`;
// Chili's provider token in App Store Connect. Not a secret: it's in every campaign link. Without it Apple counts no campaign.
const APP_STORE_PT = process.env.APP_STORE_PT || "128683636";

/** App Store link with Apple's campaign tags, so App Store Connect shows which page brought the download. 30 characters at most. */
export function storeLink(ct: string): string {
  return `${APP_STORE_URL}?pt=${encodeURIComponent(APP_STORE_PT)}&ct=${encodeURIComponent(ct)}&mt=8`;
}
// Set APP_CLIP_BUNDLE_ID (com.adityavaidya.chili.Clip) once the Showdown App Clip is live, so Safari offers it on Showdown links.
const APP_CLIP_BUNDLE_ID = process.env.APP_CLIP_BUNDLE_ID ?? "";

export const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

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
  ol.spots{list-style:none;padding:0;margin:26px 0 8px}
  ol.spots li{display:flex;align-items:center;gap:14px;padding:14px 0;border-bottom:1px solid #eadccd}
  ol.spots .n{flex:none;width:34px;height:34px;border-radius:17px;background:#8E0F1E;color:#fff;font-weight:700;
  display:flex;align-items:center;justify-content:center;font-size:16px}
  ol.spots .what{flex:1;min-width:0} ol.spots .what b{display:block;font-size:18px}
  ol.spots .what span{display:block;color:#6b625a;font-size:15px}
  ol.spots .tag{flex:none;font-size:13px;font-weight:600;color:#8E0F1E;background:#f6e3d6;border-radius:10px;padding:4px 9px}
  ol.spots a{color:inherit;text-decoration:none}
</style></head><body><main>${body}</main></body></html>`;
}

/** The pages a friend lands on from a link (invite, Showdown): Ember, with the app icon up top, so they look like Chili. */
/**
 * `newIcon` shows the 2027 logo (pages made for the campaign; the rest change when 1.3.6 is live, with Wallet and email).
 * `quietFooter` leaves the one-sentence description out, for a page that already says what Chili is.
 */
export function brandPage(title: string, body: string, meta = "", o: { newIcon?: boolean; quietFooter?: boolean } = {}) {
  const icon = o.newIcon ? "/brand/icon-2027.jpg" : "/brand/icon.jpg";
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#0B0807"><meta name="color-scheme" content="dark">
<link rel="apple-touch-icon" href="${icon}"><link rel="icon" href="${icon}">
<title>${title} · Chili</title>${meta}
<style>
  @font-face{font-family:Bric;src:url(/brand/bricolage.ttf) format("truetype");font-display:swap}
  *{box-sizing:border-box}
  body{margin:0;min-height:100vh;background:#0B0807;color:#F7EEE6;font:17px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;
    background-image:radial-gradient(70% 45% at 50% 0%,rgba(240,67,58,.30),rgba(240,67,58,0) 70%);background-repeat:no-repeat}
  main{max-width:460px;margin:0 auto;padding:56px 24px calc(40px + env(safe-area-inset-bottom))}
  .icon{display:block;width:96px;height:96px;border-radius:22px;margin:0 0 26px;
    box-shadow:0 18px 50px rgba(0,0,0,.55),0 0 0 1px rgba(255,255,255,.08),0 0 70px rgba(240,67,58,.35)}
  .kick{color:#FF9A6E;font-weight:600;font-size:15px;margin:0 0 8px}
  h1{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:40px;line-height:1.02;letter-spacing:-.5px;margin:0 0 14px}
  h1 .hot{background:linear-gradient(180deg,#FFB08A 0%,#F0433A 55%,#C21F33 100%);-webkit-background-clip:text;background-clip:text;color:transparent}
  p{margin:0 0 14px;color:rgba(247,238,230,.72)}
  .stats{display:flex;gap:10px;margin:20px 0 6px}
  .stats div{flex:1;padding:12px 14px;border-radius:16px;background:rgba(255,255,255,.06);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  .stats b{display:block;font-family:Bric,-apple-system,sans-serif;font-size:28px;line-height:1.1;color:#F7EEE6}
  .stats span{font-size:14px;color:rgba(247,238,230,.6)}
  .btn{display:block;text-align:center;text-decoration:none;font-weight:600;font-size:17px;padding:17px 22px;border-radius:30px;margin-top:14px}
  .btn.ember{margin-top:28px;color:#fff;background:linear-gradient(180deg,#FF8A5C 0%,#F0433A 55%,#A3172B 100%);
    box-shadow:inset 0 1px 0 rgba(255,255,255,.35),0 12px 30px rgba(240,67,58,.35)}
  .btn.glass{color:#F7EEE6;background:rgba(255,255,255,.08);box-shadow:inset 0 0 0 1px rgba(255,255,255,.14)}
  .btn:active{transform:scale(.97);filter:brightness(.92)}
  ol.how{list-style:none;padding:0;margin:34px 0 0;counter-reset:s}
  ol.how li{display:flex;gap:14px;align-items:center;padding:14px 0;border-top:1px solid rgba(255,236,220,.10);color:rgba(247,238,230,.8);font-size:16px}
  ol.how li::before{counter-increment:s;content:counter(s);flex:none;width:28px;height:28px;border-radius:14px;display:flex;align-items:center;justify-content:center;
    font-weight:700;font-size:14px;color:#FF9A6E;background:rgba(240,67,58,.14)}
  .code{font-family:ui-monospace,Menlo,monospace;color:#F7EEE6;font-weight:600;letter-spacing:.5px}
  footer{margin-top:40px;font-size:13px;color:rgba(247,238,230,.45)} footer a{color:rgba(247,238,230,.6)}
</style></head><body><main><img class="icon" src="${icon}" alt="Chili app icon" width="96" height="96">${body}
<footer>${o.quietFooter ? "" : "Chili is a free iPhone app that keeps your favourite restaurants, cafés and bars in one place. "}<a href="/privacy">Privacy</a> · <a href="/support">Support</a></footer>
</main></body></html>`;
}

/**
 * The App Store forgets which link sent someone, so Get Chili also copies the invite. The app's first screen sees a
 * link on the clipboard and offers Paste, which brings the invite in: friends at once, and the sender gets the credit.
 * The old copy command goes first because it finishes before the page leaves for the App Store.
 */
export function copyOnGet(link: string): string {
  return `<script>
(function(){var link=${JSON.stringify(link).replace(/</g, "\\u003c")},get=document.getElementById("get");if(!get)return;
get.addEventListener("click",function(){
  var ok=false,t=document.createElement("textarea");
  t.value=link;t.readOnly=true;t.style.cssText="position:fixed;top:0;left:0;opacity:0;font-size:16px";
  document.body.appendChild(t);
  try{t.focus({preventScroll:true});t.select();t.setSelectionRange(0,link.length);ok=document.execCommand("copy")}catch(e){}
  t.remove();
  if(!ok&&navigator.clipboard)navigator.clipboard.writeText(link).catch(function(){});
})})()
</script>`;
}

const assetDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets");
const brandAsset = (file: string) => (_req: unknown, res: import("express").Response) => {
  const f = path.join(assetDir, file);
  if (!fs.existsSync(f)) return res.status(404).end();
  res.set("Cache-Control", "public, max-age=604800").sendFile(f);
};
pagesRouter.get("/brand/icon.jpg", brandAsset("app-icon.jpg"));
pagesRouter.get("/brand/icon-2027.jpg", brandAsset("app-icon-2027.jpg"));
pagesRouter.get("/brand/chili-logo.png", brandAsset("pass/cards-2/primaryLogo@3x.png"));
pagesRouter.get("/brand/bricolage.ttf", brandAsset("bricolage-semibold.ttf"));
/**
 * The Chili card art for each eating type: wide (the You sheet's card), poster and strip (Wallet), and hero /
 * herolight (the top of Passport, dark and light mode, JPEG at @3x). Only the files we draw.
 */
pagesRouter.get("/brand/cards/:file", (req, res) => {
  const m = /^([a-z]+)-(?:(?:wide|poster|strip)@[23]x\.png|(?:hero|herolight)@3x\.jpg)$/.exec(req.params.file);
  if (!m || !(m[1] in CARD_COLOURS)) return res.status(404).end();
  return brandAsset(`pass/cards/${req.params.file}`)(req, res);
});

/** The same for the card from app 1.3.6 (assets/pass/cards-2), where the app draws the card itself. */
pagesRouter.get("/brand/cards2/:file", (req, res) => {
  const m = /^([a-z]+)-(?:(?:poster|strip)@[23]x\.png|(?:hero|herolight)@3x\.jpg)$/.exec(req.params.file);
  if (!m || !Object.hasOwn(CARD_2, m[1])) return res.status(404).end();
  return brandAsset(`pass/cards-2/${req.params.file}`)(req, res);
});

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
          // The guide's App Store button stays on the web, so its owner can see who it brought in.
          components: [{ "/": "/g/*/get", exclude: true }, { "/": "/g/*" }, { "/": "/@*/*" }, { "/": "/invite/*" }, { "/": "/showdown/*" }, { "/": "/o/*" }, { "/": "/l/*" }, { "/": "/h/*" }],
        },
      ],
    },
    // The Showdown App Clip: play from a link without installing Chili.
    appclips: { apps: [`${env.appleTeamId}.com.adityavaidya.chili.Clip`] },
  });
});

pagesRouter.get("/privacy", (_req, res) => {
  res.type("html").send(page("Privacy policy", `
<h1>Privacy policy</h1><p class="muted">Last updated 31 December 2026</p>
<p>Chili is a personal log of the restaurants, cafés and bars you visit. This page explains what we keep and why.</p>
<h2>What we store on our servers</h2>
<p>Your account (your name, your email address from Apple or Google, and an account ID), the places you log and what you note about them (date, verdict, ranking, time of day, vibe, notes and the first names of who you went with), the photos you add to your visits, your lists, your friends and the people you've blocked, and any reports you send.</p>
<h2>Your age</h2>
<p>Accounts are for people aged 16 and over. When you sign in we keep that you said so, the day, and whether it was your own word or came from your Apple Account. We never get your birthday or your exact age. If your iPhone asks to share your age range, the range stays on your phone; all we get is whether you're 16 or over. We use it for nothing else.</p>
<h2>Your photos</h2>
<p>Photos you add to a visit are backed up to your account so they follow you to a new phone. They're stored privately with Cloudflare R2. Who else sees them depends on your account: see Public and private accounts below. The files we show to anyone who isn't your friend have the place and time they were taken removed first. Your name, username and profile photo can be seen by people signed in to Chili, unless you've blocked them.</p>
<h2>Receipts</h2>
<p>When you snap a receipt, your phone reads it on the device. Only if it can't read it clearly do we send that one photo to Google's Gemini service to read the items and total. Google processes it under its paid terms, which don't use it to train its models, and we don't keep the photo. Just the items and amounts you save are stored with your visit.</p>
<h2>Ask Chili</h2>
<p>When you ask Chili a question, it needs to understand your words. If you say yes the first time, we send what you typed in that conversation, today's date and what we understood from it to Claude, an AI made by Anthropic. When you ask for somewhere to go, we also send the city you're asking about and a list of places there that Chili could suggest, so it can choose the ones that suit you. When you plan a trip by typing where and when, and your phone can't work it out, we send that sentence and today's date to Claude too, with the same yes and never without it. Your calendar is never sent. We never send your visits, your photos, your name, your account, your friends or your exact location, though anything you type yourself, such as a friend's name, is part of what is sent. Anthropic doesn't use it to train its models by default, and deletes it within 30 days unless it has to keep it longer by law or to look into misuse. Every place comes from your own visits, your friends' or real votes from people and guides: the AI can choose between them and write a line to go with them, but it can't add one. We don't store your conversations or what you type to plan a trip. If you say no, Ask and trips still work by matching your words on your phone. You can change your mind in your profile.</p>
<h2>Booking a table</h2>
<p>When you ask Chili to book, it opens the place's own booking page, a message or a call. The day, time and number of people you chose are filled in where that page allows it, so the place or its booking company receives them from you, under its own privacy policy. We don't store what you book: it stays on your phone. If you're not on Chili Pro, we keep only that you've used this month's booking.</p>
<h2>Trips and calendar</h2>
<p>If you let Chili read your calendar to plan a trip, that happens on your phone. Only the city or country you're going to is sent to us, to find good places there, never your events. When you're signed in, the trips Chili plans (the cities, the dates and the places it picked) are saved to your account, so a new phone has them. A table that came from your calendar is left out. Nobody else can see your trips, and one you delete is deleted here too.</p>
<h2>What you like, and your goals</h2>
<p>When you're signed in, your goal for the year, your taste settings, the places you marked "Not for me" and what you chose for a city guide are saved to your account, so a new phone has them. Nobody else can see them.</p>
<h2>Your city guides</h2>
<p>If you share a city guide, anyone with its link can see your name, the places in it and what you wrote about them. A photo appears only if you picked it for that guide. We count how often a guide is opened and saved, not who opened it. You can stop sharing it at any time.</p>
<h2>Where you are</h2>
<p>When you ask for somewhere near you, your phone sends where you are so we can look there. We may ask Google for well-rated places around that spot, with nothing that says it's you, and we don't store it.</p>
<h2>What never leaves your phone</h2>
<p>Apart from that, your precise location stays on your device. If you turn on walk-past nudges, your phone watches for the places on your hit list itself; your location isn't sent to us. When you arrive in a new city, only the city's name is sent, to find your friends' favourites there. Calendar events and photo metadata used by the "From calendar" and "From a photo" shortcuts are read on your device only.</p>
<h2>Finding friends from your contacts</h2>
<p>Only if you tap Find friends from contacts and allow access. Your phone turns each email address and phone number in your contacts into a one-way code (a SHA-256 hash) and sends just those codes, to see who is already on Chili. Names, numbers and addresses themselves never leave your phone. Codes that match nobody yet are kept for up to 180 days, only so we can tell you when that person joins Chili ("Sam just joined"); they're deleted once used, after 180 days, or when you delete your account. Nobody is added or messaged without you choosing to.</p>
<h2>Your phone number</h2>
<p>Optional. If you turn on "Let friends find me by phone", we text your number a code through Google Firebase to check it's yours. We then keep only a one-way code (SHA-256 hash) of the number, never the number itself, so friends who have you in their contacts can find you. Turn it off in your profile at any time and the code is deleted.</p>
<h2>Public and private accounts</h2>
<p>From version 1.3.6, Chili works like most apps where you follow people. A new account starts public, and the screen where you pick your username says so, with a switch to make it private. If Apple tells the app that you're under 18, it starts private. You can change it at any time in your profile, under Privacy.</p>
<p><b>Public:</b> anyone signed in to Chili can open your profile and follow you, and sees your visits: the place, your verdict, what you ordered, your note, your photos and videos, and the month you went. They also see who follows you and who you follow.</p>
<p><b>Private:</b> people ask to follow you, and see none of that until you say yes. Until then they see your name, username, profile photo, how many places you've logged, and how many people you follow and are followed by.</p>
<p><b>Friends</b> are two people who follow each other. Only friends see the exact day of a visit, and only friends can see who you were with and what you paid, if you switch each of those on. If you turn off "Let people see my visits", nobody sees them, whichever account you have.</p>
<p><b>Shared visits:</b> when you say you were on a visit with someone, everyone on it, also someone who was asked and hasn't answered yet, sees your name and its place, day and bill, and your rating there once you've added one, also people who aren't your friends and whichever settings you choose above. If the form you saved it on says that everyone on the visit can see all of it (Chili does from the version after 1.3.6), they also see your photos, videos, dishes, vibes and notes on it, as soon as you add them, including someone who was invited and hasn't answered yet, whichever settings you choose above. On visits saved with an earlier version, your photos and videos are shown only to people who can see them on your other visits. If you had an account before 1.3.6 and haven't chosen public or private yet, the friends who were with you see them too.</p>
<p>If you had an account before 1.3.6, nothing opens up by itself: until you choose public or private, only friends you've accepted can see your visits, as before. If you make a private account public, the people waiting for your yes become followers. If you make a public account private, the followers you have stay, and you can remove any of them; they aren't told.</p>
<p>If you follow someone, or they follow you, your name and profile photo can appear in their lists of followers, even if your own account is private. Anyone you've blocked can't see you anywhere in Chili, and stops following you.</p>
<p>If you turn on "Public best-spots page" in your profile, anyone with your link can see your top 10 places: each place's name, type and area, and whether you'd go back. Never dates, notes, photos or who you went with. It's off until you turn it on, search engines are asked not to list it, and turning it off hides it straight away.</p>
<p>With that setting on, Chili can also tell a friend when you've both saved the same place or both been there, and show your favourites in a city when a friend travels there. Turning it off stops all of this.</p>
<h2>Just me visits, usernames and search</h2>
<p>A visit marked "Just me" is never shown to anyone else or counted anywhere they can see: not on your profile, the feed, leaderboards, picks, shared visits or public pages. If you pick a username (once you confirm it, you can't change it yourself, but you can ask us to), people signed in to Chili can find you by it or by your name. What they see then depends on whether your account is public or private. Without a username you don't appear in search. If you ask for a change, we keep what you asked for and your reason until you delete your account. Muting someone hides their visits from your feed and stops their alerts; they aren't told.</p>
<p>When you open a friend's take on a place, we remember that you saw it for up to 180 days. If you then go there for the first time and love it, that friend is told it was thanks to them. A "Just me" visit never does this, and neither does any visit while your visits are hidden from friends.</p>
<p>If a friend sends you a link to a visit you shared, its page shows who sent it, the place, the day, how many of you were there, whether your friend has rated it and added photos (never what they said, or the photos), and your part of the bill if there is one, so keep the link to yourself. It works for one person, and stops after 60 days. Until 30 December 2026 you could also rate the visit on that page. If you did, we keep that verdict with the name your friend typed for you, and your friend and the others who were there can see it. It's deleted with the visit, or when your friend takes your name off it.</p>
<h2>Likes, comments, crews and shared lists</h2>
<p>Likes and comments you leave on a visit are seen by the person whose visit it is and by everyone who can see that visit. Crews and lists you build with friends are seen by the people in them. A crew link lets anyone who has it see the crew's name, how many people are in it and the sender's first name, and join it as the sender's friend. It stops working after 30 days, or sooner if someone in the crew turns it off. Comments and names are checked for offensive words before they're saved, and anything reported is reviewed. Whoever at Chili deals with a report can see who sent it. The person it's about is never told.</p>
<h2>Messages between friends and in crews</h2>
<p>In versions of Chili with chats, you can write to a friend and send them places. Only the two of you see that chat, and only while you're friends. We keep what you send (your words, the place, any link with it, your reactions, who wants to go and the day you pick) on our servers so it's on both phones. We also keep how far each of you has got in the chat, so you can see that a message has arrived or been read. You can switch off read in Chili, and then neither of you sees it. Messages are encrypted on their way to us, but they aren't end-to-end encrypted: if someone reports one, an editor reads that message to deal with it, and a word filter checks messages as they're sent. We don't read your chats otherwise, and nothing in them is used for ads. Alerts about a message pass through Apple and can show its words; you can switch them off.</p>
<p>Take back a message and it goes from both phones. If you delete your account, your chats go with it. A message someone reported stays on the report. Our nightly backups are deleted after 30 days, so a copy can last that long there.</p>
<p>A crew can have a chat too. A crew can include people who aren't your friends, and being in one doesn't put you in its chat: you choose to join it. Everybody in the chat sees your name, your photo and what you write there, except somebody you've blocked or who has blocked you, and people only see what's written after they joined. We keep the places, votes and trips sent in it like any other message. A trip goes with its days and places, and with nothing from your calendar. If you leave, what you wrote stays for the people who were there, and you can take it back before you go. If somebody reports a crew, its name, who is in it and its latest messages go to the person who deals with reports.</p>
<h2>Links you share with Chili</h2>
<p>Share a TikTok or a web page with Chili and our server reads its title and caption to look for the place. We don't keep them, unless you send the place to a friend, when the link goes with it. For Instagram we don't open the page: you tell Chili which place it is, or share a screenshot, which your phone reads itself.</p>
<p>When you say which place a post is about, we keep the post's address and that place, so the next person who shares the same post doesn't have to look for it. Nobody is told it was you. Delete your account and your answers go with it.</p>${inboxOn() ? `
<p>If you connect Instagram, you can also send a Reel or post to @chili.app as a message. Instagram passes messages sent there to our server. We keep the number Instagram gives your account, so we know it's you, and the place names in the post's title until you've picked the place, for 30 days at most. We don't keep the video, its caption or anything you write there. Disconnect at any time and it's all deleted.</p>` : ""}
<h2>Pages you choose to share</h2>
<p>If you send friends the three places you named when you set Chili up, anyone with that link sees your first name and those places: their names, types and areas, nothing else. </p>
<p>If you share a list or your Hot Takes, anyone with that link can see what's on it: place names and areas, and for Hot Takes your first name and the counts on your card. Never your dates, notes, photos or who you went with. City pages and "Loved on Chili" venue pages only show places that at least three different people rated highly, never who they were.</p>
<h2>Keeping Chili working</h2>
<p>We count which days you open the app and where you first came from (for example a friend's invite link), to understand how Chili grows. When you set Chili up, we add one to a daily count for each setup screen reached, with nothing that says it was you. If your phone sends Apple's crash and performance reports, we keep those for a few weeks to fix bugs; they contain app details, not your data. None of this is used for ads or shared with anyone.</p>
<h2>Chili Pro</h2>
<p>Apple takes the payment and handles refunds; we never see your card. We keep which plan you have, its price and when it runs until, so your card finish works in Apple Wallet and we know how many people have Pro.</p>
<h2>Services we use</h2>
<p>Sign in with Apple and Google Sign-In to sign you in. Apple Maps to search for places, Google Places for photos of venues (we send Google the place name and location, never anything about you), Google Gemini to read receipts the phone couldn't, and Anthropic's Claude to understand what you ask in Ask Chili and what you type to plan a trip, if you allow it. OpenStreetMap data to count how many places a city has. Our servers are hosted on Railway, and visit photos are stored with Cloudflare R2.</p>
<h2>What we don't do</h2>
<p>We don't sell your data, show ads, or track you across other apps or websites.</p>
<h2>Deleting your data</h2>
<p>Delete your account from Profile in the app. Everything we store about you, photos included, is removed straight away, apart from what the next lines say.</p>
<p>Reports stay, so that something harmful isn't forgotten because an account was deleted. A report you made loses your name, and what you wrote on it goes once we've dealt with it. A report about something you wrote keeps those words, without your name. Reports we've dealt with are deleted after a year.</p>
<p>If we take something of yours down, the note in the app that tells you why is kept for a year too, or until you delete your account. We keep what we took down for 30 days, so it can go back if you object and you're right.</p>
<p>Very rarely, something reported to us may be evidence of a crime, such as harm to a child. Then we keep a copy of it, with whose account it came from, for up to a year for the police, even if the account is deleted. For a message, that includes the messages around it. We keep it only for that, and delete it afterwards.</p>
<h2>Contact</h2><p>${writeTo()}</p>`));
});

pagesRouter.get("/terms", (_req, res) => {
  const from = termsFrom() && TERMS_UPDATED;
  res.set("Cache-Control", "no-cache");
  if (!from) return res.redirect(302, APPLE_LICENCE);
  res.type("html").send(page("Terms", `
<h1>Chili's terms</h1><p class="muted">Last updated ${esc(from)}</p>
${termsBody(writeTo())}
<p><a class="inline" href="${APPLE_LICENCE}">Apple's standard licence</a>. How we handle what you store is in the <a class="inline" href="/privacy">privacy policy</a>.</p>`));
});

pagesRouter.get("/parents", (_req, res) => {
  res.type("html").send(page("For parents", `
<h1>For parents</h1>
<p>Chili is where people keep the restaurants, cafés and bars they've been to, and share them with friends. This page says what it shows and how to set limits.</p>
<h2>Who it's for</h2>
<p>Accounts are for people aged 16 and over. If a child younger than that has one, write to ${writeTo()} with their name or @username on Chili. We'll look at it within 48 hours, and sooner if a child may be in danger.</p>
<h2>What they can see</h2>
<p>Places to eat and drink, including bars, and what other people wrote about them. That can include photos, comments and, in some countries, chats. There are no ads.</p>
<h2>Who can see them</h2>
<p>Friends they've said yes to, and other people on Chili if their account is public. They can change that in Profile, then Privacy. A single visit can be set to "Just me", and visits can be hidden from everyone there too.</p>
<h2>Setting limits on an iPhone</h2>
<ul>
<li>In Settings, open Screen Time and choose your child's name. App Limits sets how long Chili can be used each day, and Downtime when it can't be opened at all.</li>
<li>The same place lets you decide which age ratings of apps can be installed, and whether your child asks you before getting one.</li>
<li>With Family Sharing, you can also choose whether your child's age range is shared with apps. Chili asks for it when somebody new signs up. We only learn whether they're 16 or over, never a birthday.</li>
</ul>
<p>Apple's own guide: <a class="inline" href="https://support.apple.com/108806">Use Screen Time on your iPhone and iPad</a>.</p>
<h2>If something is wrong</h2>
<p>Any post, comment, message or person can be reported in the app, and one reason is "A child is being harmed". We look at those before anything else. They can also block somebody, who then can't see them or write to them. In some countries a crew has a chat, and a crew can include people your child isn't friends with. Your child is only in that chat if they choose to join it, and can leave it at any time.</p>
<p>If a child is in danger now, call the police first. In the UAE, that's 999, and the Ministry of Interior's child protection line is 116111.</p>
<h2>If it's getting too much</h2>
<p>Alerts can be turned off one kind at a time in Profile, then Notifications. An account can be deleted in Profile at any time, straight away.</p>
<p><a href="/privacy">Privacy policy</a> · <a href="/support">Support</a></p>`));
});

pagesRouter.get("/support", (_req, res) => {
  res.type("html").send(page("Support", `
<h1>Support</h1>
<p>Stuck, found a bug, or want to report someone? Write to ${writeTo()} and we'll reply within two working days.</p>
<h2>Common questions</h2>
<p><b>Where are my photos?</b> On your phone and backed up to your account, so they come back when you sign in on a new phone. If your account is public, people on Chili can see them on your visits; if it's private, only the people you've let follow you can.</p>
<p><b>How do I add a friend?</b> Friends tab, then Invite. Send the link. When they open it, you're friends. You can also find someone by name and follow them.</p>
<p><b>How do I report or block someone?</b> Open their profile and tap the three dots, or press and hold their post in the feed, then choose Report or Block. Manage blocked people in Profile.</p>
<p><b>How do I delete my account?</b> Profile, then Delete account. It's immediate and permanent.</p>
<p><a href="/parents">For parents</a> · <a href="/privacy">Privacy policy</a>${termsFrom() ? ` · <a href="/terms">Terms</a>` : ""}</p>`));
});

// The picture WhatsApp, iMessage and others show under an invite link.
const ogInvite = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/og-invite.png");
pagesRouter.get("/og/invite.png", (_req, res) => {
  if (!fs.existsSync(ogInvite)) return res.status(404).end();
  res.set("Cache-Control", "public, max-age=86400").sendFile(ogInvite);
});
// The same picture as a small JPEG: WhatsApp skips preview pictures over about 300 KB.
pagesRouter.get("/og/invite.jpg", brandAsset("og-invite.jpg"));
pagesRouter.get("/og/creators.jpg", brandAsset("og-creators.jpg"));

/** What the phone in their hand can do with a link: install Chili, or not. A tablet or phone that isn't Android's or Apple's reads as a computer. */
type Device = "iphone" | "android" | "computer";
const deviceOf = (req: import("express").Request): Device => {
  const ua = req.get("user-agent") ?? "";
  return /android/i.test(ua) ? "android" : /iPhone|iPod|iPad/.test(ua) ? "iphone" : "computer";
};

/** A code to point the phone's camera at, dark on cream so every camera reads it. */
function qrSvg(url: string): string {
  const { modules } = QRCode.create(url, { errorCorrectionLevel: "M" }), n = modules.size;
  let d = "";
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) if (modules.get(r, c)) d += `M${c} ${r}h1v1h-1z`;
  return `<svg class="qr" viewBox="-3 -3 ${n + 6} ${n + 6}" role="img" aria-label="Code that opens this page on your iPhone" shape-rendering="crispEdges"><path fill="#0B0807" d="${d}"/></svg>`;
}

/**
 * What to do next, by device. iPhone: Get Chili, which copies `carry`, then Paste. Computer: a code for the phone's
 * camera (an iPad says it's a Mac, so one with a touch screen gets the iPhone's). Android: `android`, and no button.
 */
function nextStep(o: { device: Device; why: string; android: string; ct: string; carry: string; self: string; appLink: string; then: string; note: string }): string {
  if (o.device === "android") return `<p>${o.android}</p>`;
  const phone = `<p>${o.why}</p>
<a class="btn ember" id="get" href="${storeLink(o.ct)}">Get Chili, it's free</a>
<ol class="how">
<li><span>Open Chili and tap Paste. The button above copied your invite.</span></li>
<li><span>${o.then}</span></li>
</ol>
<a class="btn glass" href="${o.appLink}">I have Chili, open it</a>
<p class="note">${o.note}</p>`;
  if (o.device === "iphone") return `${phone}${copyOnGet(o.carry)}`;
  return `<div id="phone" hidden>${phone}</div>
<div id="desk"><p>${o.why}</p><div class="scan">${qrSvg(o.self)}<p><b>Chili lives on your iPhone</b>Point its camera here and carry on there.</p></div></div>
<script>if(navigator.maxTouchPoints>1&&/Mac/.test(navigator.platform)){document.getElementById("phone").hidden=false;document.getElementById("desk").hidden=true}</script>${copyOnGet(o.carry)}`;
}

/** A link that leads nowhere any more says which kind of nowhere, and what to do about it. */
function deadEnd(o: { device: Device; kick: string; title: string; hot: string; text: string; ct: string; openLink?: string }): string {
  const get = `<a class="btn ${o.openLink ? "glass" : "ember"}" href="${storeLink(o.ct)}">Get Chili on the App Store</a>`;
  return brandPage("Chili", `${GUEST_STYLE}
<p class="kick">${o.kick}</p>
<h1>${o.title} <span class="hot">${o.hot}</span></h1>
<p>${o.text}</p>
${o.device === "android" ? "" : `${o.openLink ? `<a class="btn ember" href="${o.openLink}">Open Chili</a>\n` : ""}${get}`}`,
  `<meta name="robots" content="noindex">${o.device === "android" ? "" : `<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}${o.openLink ? `, app-argument=${o.openLink}` : ""}">`}`);
}

pagesRouter.get("/invite/:code", async (req, res) => {
  const code = cleanInviteCode(req.params.code);
  // The owner's signature (see lib/inviteKey.ts), passed on to the app so Accept makes you friends at once.
  const k = typeof req.query.k === "string" && /^[A-Za-z0-9_-]{16}$/.test(req.query.k) ? req.query.k : "";
  const ip = req.ip || "unknown";
  // Name the friend who sent it, and how much they've logged, so the link preview feels personal.
  // Wrong codes are counted per IP (lib/inviteLookup.ts).
  const inviter = await findInviter(code, ip);
  const first = firstNameOf(inviter?.displayName);
  // A crew link is the sender's invite link with a crew on it (routes/crews.ts). Run out, it's a plain invite again.
  const c = inviter ? crewToken(req.query.c) : null;
  const peek = c ? await crewLinkPeek(c, ip).catch(() => null) : null;
  const crew = peek && peek.inviterId === inviter!.id ? peek.crew : null;
  // Or the three places they named in setup, (lib/three.ts).
  const three = inviter && !crew ? await threeOf(inviter.id, req.query.t) : null;
  const query = [k && `k=${k}`, crew && `c=${c}`, three && `t=${req.query.t}`].filter(Boolean).join("&");
  const appLink = esc(`yournextspot://invite/${code}${query ? `?${query}` : ""}`);
  const spots = inviter ? await prisma.visitEntry.count({ where: { userId: inviter.id, justMe: false } }).catch(() => 0) : 0;
  const who = first ? esc(first) : "A friend";
  const crewName = crew ? esc(crew.name) : "";
  const threeName = three ? esc(threeTitle(first, three)) : "";
  const title = crew ? `Join ${crewName} on Chili` : three ? threeName : first ? `${who} invited you to Chili` : "You're invited to Chili";
  const desc = crew
    ? `${crew.count > 1 ? `${crew.count} people so far. ` : ""}One list, one map of everywhere you all eat and drink, and whose turn it is to pick.`
    : three
    ? three.map((t) => esc(t.name)).join(", ")
    : spots > 1
    ? `${who} has logged ${spots} spots. Swap restaurants, cafés and bars, and see where they'd go back.`
    : "Log every restaurant, café and bar you love, and swap spots with friends.";
  const device = deviceOf(req);
  const base = `${req.protocol === "http" && req.get("x-forwarded-proto") !== "https" ? "http" : "https"}://${req.get("host")}`;
  const meta = `
<meta property="og:site_name" content="Chili">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${desc}">
<meta property="og:image" content="${three && drawable(three, first) ? `${base}/og/three/${code}/${req.query.t}.png` : `${base}/og/invite.jpg`}">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${three ? desc : "The Chili app icon: You're invited to Chili for iPhone"}">
<meta property="og:type" content="website"><meta property="og:url" content="${base}/invite/${code}${three ? `?${esc(query)}` : ""}">
<meta name="twitter:card" content="summary_large_image">
<meta name="robots" content="noindex">${device === "android" ? "" : `
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=${appLink}">`}`;
  const them = first ? who : "your friend";
  // A code nobody has any more brings in no friend, so the page promises none.
  const next = inviter
    ? nextStep({
        device, ct: crew ? "crew" : three ? "three" : "invite", why: three ? THREE_WHY(them) : desc, appLink,
        carry: `${base}/invite/${code}${query ? `?${query}` : ""}`, self: `${base}/invite/${code}${query ? `?${query}` : ""}`,
        android: `${three ? "" : `${desc} `}Chili is on iPhone for now, so there's nothing to install on this phone yet.`,
        then: crew ? `Make your account. You're in the crew, and friends with ${them}.` : `Make your account. You're friends with ${them}.`,
        note: `No Paste button? Tap this link again once Chili's on your iPhone, or type <span class="code">${code}</span> in Friends.`,
      })
    : `<p>${desc}</p>${device === "android" ? "<p>Chili is on iPhone for now, so there's nothing to install on this phone yet.</p>" : `<a class="btn ember" href="${storeLink("invite")}">Get Chili, it's free</a>`}`;
  res.set("Cache-Control", "no-store").type("html").send(brandPage(title, `${GUEST_STYLE}
${three ? "" : `<p class="kick">${first ? `An invite from ${who}` : "You're invited"}</p>`}
<h1>${three ? threeName : crew ? `${who} wants you in <span class="hot">${crewName}</span>` : first ? `${who} wants you on <span class="hot">Chili</span>` : `Come join <span class="hot">Chili</span>`}</h1>
${three ? `<ul class="three">${three.map((t) => `<li style="background:linear-gradient(200deg,${THREE_LOOK[t.experience].join(",")})"><b>${esc(t.name)}</b><span>${esc(threeLine(t, threeCity(three)))}</span></li>`).join("")}</ul>` : ""}
${next}`, meta));
});
const THREE_WHY = (them: string) => `Add yours and ${them} can see them.`;

/** The picture under a link with someone's three on it. */
pagesRouter.get("/og/three/:code/:file", async (req, res) => {
  const token = /^(.{12})\.png$/.exec(req.params.file)?.[1];
  const inviter = await findInviter(cleanInviteCode(req.params.code), req.ip || "unknown");
  const three = inviter && token ? await threeOf(inviter.id, token) : null, first = firstNameOf(inviter?.displayName);
  if (!three || !drawable(three, first)) return res.redirect(302, "/og/invite.jpg");
  // Not for long: the places can change under the same link.
  res.set("Cache-Control", "public, max-age=600").type("png").send(threePicture(first, three));
});

/**
 * A guest link from a shared visit (routes/outings.ts guest-link): someone logged a place with you and you're not on
 * Chili yet. The page has one job, getting you the app, where the rating, the photos and the bill are. It says who, where
 * and when, and your own part of the bill, which nobody should need an account to see. Of the others at the table, how
 * many; never who, their verdicts or photos. The preview a chat app draws from the link leaves out the day and the money.
 */
const GUEST_TOKEN = /^[A-Za-z0-9_-]{16}$/;

/** The link and who sent it, or why it leads nowhere. "missing" is also what a deleted visit, a banned sender and a guess look like. */
async function openGuestLink(raw: string, ip: string) {
  const link = GUEST_TOKEN.test(raw) && inviteMisses.allowed(ip)
    ? await prisma.outingGuest.findUnique({
        where: { token: raw },
        include: { outing: { select: { place: true, visitDate: true, moment: true, bill: true, paidBy: true, tabMarks: true, guests: true,
          members: { select: { userId: true, status: true, user: { select: { displayName: true } } } } } } },
      }).catch(() => null)
    : null;
  if (!link) inviteMisses.hit(ip);
  const inviter = link ? await prisma.user.findUnique({ where: { id: link.invitedById }, select: { displayName: true, bannedAt: true, friendCode: true, inviteCode: true } }).catch(() => null) : null;
  if (!link || !inviter || inviter.bannedAt) return { state: "missing" as const };
  // They've deleted their visit, and others at the table have kept theirs: it isn't the sender's to show any more.
  if (link.outing && !link.claimedById && link.outing.members.find((m) => m.userId === link.invitedById)?.status !== "joined") return { state: "missing" as const };
  const first = firstNameOf(inviter.displayName);
  if (link.claimedById) return { state: "used" as const, first };
  if (guestLinkExpired(link)) return { state: "old" as const, first };
  return { state: "open" as const, link, first, code: inviter.friendCode ?? inviter.inviteCode };
}
type GuestLink = Extract<Awaited<ReturnType<typeof openGuestLink>>, { state: "open" }>["link"];

/** Whoever sent the link has rated it themselves, and how many photos and videos they added. Which way, and the photos, stay in the app. */
async function senderDid(link: GuestLink): Promise<{ rated: boolean; photos: number }> {
  const v = link.outingId ? await prisma.visitEntry.findFirst({ where: { userId: link.invitedById, outingId: link.outingId, justMe: false, ...NOT_REPORTED, verdict: { not: null } }, select: { clientKey: true } }) : null;
  const photos = v?.clientKey ? await prisma.cloudPhoto.count({ where: { userId: link.invitedById, visitClientKey: v.clientKey, uploaded: true, contentType: { startsWith: "image/" } } }) : 0;
  return { rated: Boolean(v), photos };
}

/**
 * The money line, or null when there's no bill or no part of it is theirs: then the page never mentions money.
 * Still owed (what's left of it), said to be paid, settled, or they paid for the table themselves.
 */
function guestMoney(link: GuestLink): { label: "owe" | "share" | "paid"; sum: string; small?: string } | null {
  const o = link.outing, bill = o?.bill as unknown as Bill | null | undefined;
  if (!o || !bill) return null;
  const mine = nameKey(link.name), country = (o.place as { country?: string | null } | null)?.country;
  const show = (cents: number) => showMoney(bill.currency, cents, country);
  if (o.paidBy === mine) return bill.total > 0 ? { label: "paid", sum: show(toCents(bill.total)) } : null;
  if (o.paidBy) {
    const d = debtsOf(bill, country, o.paidBy, o.tabMarks).find((x) => x.debtor === mine && !x.back);
    if (!d) return null;
    if (d.cents === 0) return { label: "share", sum: show(d.share), small: "All settled" };
    return { label: o.paidBy === userKey(link.invitedById) ? "owe" : "share", sum: show(d.cents), ...(d.claimed ? { small: "You've said it's paid" } : {}) };
  }
  const cents = shares(bill, country).filter((x) => shareKey(x) === mine).reduce((n, x) => n + toCents(x.amount), 0);
  return cents > 0 ? { label: "share", sum: show(cents) } : null;
}

/** "Dinner with Maya": the time of day the app saves (Models.swift moments), in words that fit in front of a name. */
const MOMENT: Record<string, string> = {
  breakfast: "Breakfast", brunch: "Brunch", lunch: "Lunch", dinner: "Dinner", afternoon: "An afternoon", evening: "An evening",
  "late night": "A late night", morning: "A morning", "early morning": "An early morning", midday: "Midday",
};

pagesRouter.get("/o/:token", async (req, res) => {
  const token = String(req.params.token), ip = req.ip || "unknown";
  res.set({ "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" }).type("html");
  const open = await openGuestLink(token, ip), device = deviceOf(req);
  if (open.state !== "open") {
    const from = open.state !== "missing" && open.first ? esc(open.first) : "whoever sent it";
    const kick = open.state !== "missing" && open.first ? `From ${from}` : "Chili";
    return res.status(open.state === "missing" ? 404 : 410).send(deadEnd({
      device, kick, ct: "guest", ...({
        used: { title: "This one's already", hot: "been opened", text: `If that was you, the visit's in Chili. If it wasn't, ask ${from} for a link of your own.`, openLink: `yournextspot://outing/${token}` },
        old: { title: "This link has", hot: "run out", text: `They last 60 days. Ask ${from} for a new one, and the visit comes with it.` },
        missing: { title: "We can't find", hot: "this visit", text: "It may have been deleted, or the link got cut short on its way to you. Ask whoever sent it for a new one." },
      })[open.state],
    }));
  }
  const { link, first, code } = open, android = device === "android";
  const who = first ? esc(first) : "A friend", them = first ? who : "your friend";
  const p = (link.outing?.place ?? link.place ?? {}) as Record<string, unknown>;
  const words = (k: string) => (typeof p[k] === "string" ? (p[k] as string).trim() : "");
  const place = words("name") ? esc(words("name")) : "a spot";
  const area = [...new Set([words("area"), words("city")].filter(Boolean))].map(esc).join(", "), kind = KIND[words("experience")];
  const where = kind && area ? `${kind} in ${area}` : area;
  const day = link.outing?.visitDate;
  // Last summer needs its year, last week doesn't.
  const long = day && Date.now() - day.getTime() > 180 * 86_400_000;
  const when = day?.toLocaleDateString("en-GB", { ...(long ? { year: "numeric" } : { weekday: "long" }), day: "numeric", month: "long", timeZone: "UTC" });
  // How many, never who: the others at the table didn't send this link.
  const there = (link.outing?.members ?? []).filter((m) => m.status === "invited" || m.status === "joined");
  const others = link.outing ? there.filter((m) => m.userId !== link.invitedById).length
    + guestsBesides(link.outing.guests, there.map((m) => m.user)).filter((n) => nameKey(n) !== nameKey(link.name)).length : 0;
  const money = guestMoney(link);
  const appLink = `yournextspot://outing/${token}`;
  const title = `${who} logged ${place} with you`;
  const desc = "It's waiting for you in Chili. Say what you thought and see if you agree.";
  const base = `${req.protocol === "http" && req.get("x-forwarded-proto") !== "https" ? "http" : "https"}://${req.get("host")}`;
  const meta = `
<meta property="og:site_name" content="Chili">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${desc}">
<meta property="og:image" content="${base}/og/invite.jpg">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:type" content="website"><meta property="og:url" content="${base}/o/${token}">
<meta name="twitter:card" content="summary_large_image">
<meta name="robots" content="noindex">${android ? "" : `
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=${appLink}">`}`;
  const row = (name: string, value: string) => `<div><dt>${name}</dt><dd>${value}</dd></div>`;
  const label = money && { owe: `You owe ${them}`, share: "Your share", paid: "You paid" }[money.label];
  const facts = [
    when ? row("When", when) : "", where ? row("Where", where) : "",
    others ? row("Who", `${who}, you and ${others} ${others === 1 ? "other" : "others"}`) : "",
    money ? row(label!, `${esc(money.sum)}${money.small ? `<small>${money.small}</small>` : ""}`) : "",
  ].join("");
  const did = await senderDid(link);
  const why = did.photos ? `${who} has rated it and added ${did.photos === 1 ? "a photo" : `${did.photos} photos`}. Open it in Chili to see everything on it, and add your own rating.`
    : did.rated ? `${who} has rated it. Open it in Chili to see what they said, and add your own rating.`
    : "It's waiting for you in Chili. Rate it, add your photos, and never lose the place.";
  const moment = MOMENT[link.outing?.moment?.trim().toLowerCase() ?? ""];
  // Both the versions out there read this one link after the install (first screen, Paste). From 1.3.6 the app knows
  // the /o/ part; 1.3.5 only knows invites, and its key is this same one-use token (POST /friends/invite).
  const carry = `${base}/o/${token}${code ? `/invite/${encodeURIComponent(code)}?k=${token}` : ""}`;
  const go = nextStep({
    device, why, ct: "guest", carry, self: `${base}/o/${token}`, appLink,
    android: `Chili is on iPhone for now, so there's nothing to install on this phone. ${money?.label === "owe" && !money.small ? `Settle up with ${them} however you usually do.` : `Send ${them} a message to say what you thought.`}`,
    then: `Make your account. The visit's there, and so is ${them}.`,
    note: "No Paste button? Come back and tap this link again once Chili's on your iPhone.",
  });
  res.send(brandPage(title, `${GUEST_STYLE}
<p class="kick">${moment ? `${moment} with ${them}` : `From ${who}`}</p>
<h1>${who} logged <span class="hot">${place}</span> with you</h1>
${facts ? `<dl>${facts}</dl>` : ""}
${go}`, meta));
});

/** What Get Chili copies, opened in a browser after all: the same page. */
pagesRouter.get("/o/:token/invite/:code", (req, res) => res.redirect(302, `/o/${encodeURIComponent(String(req.params.token))}`));

// The button is on the first screen of the smallest iPhone, under the longest names.
const GUEST_STYLE = `<style>
  main{padding-top:20px} .icon{width:52px;height:52px;border-radius:12px;margin-bottom:14px} h1{font-size:clamp(28px,9vw,38px);overflow-wrap:anywhere}
  .three{list-style:none;margin:20px 0;padding:0;display:grid;gap:10px} .three li{padding:16px 18px;border-radius:22px;color:#FFF5EA;overflow-wrap:anywhere} .three b{display:block;font:600 23px/1.15 Bric,-apple-system,sans-serif} .three span{font-size:15px;opacity:.86}
  dl{margin:16px 0;border-radius:20px;background:rgba(255,255,255,.07);box-shadow:inset 0 0 0 1px rgba(255,255,255,.12);padding:2px 18px}
  dl div{display:flex;gap:16px;justify-content:space-between;align-items:baseline;padding:11px 0;border-top:1px solid rgba(255,255,255,.1)} dl div:first-child{border-top:0}
  dt{flex:none;max-width:50%;color:rgba(247,238,230,.72);overflow-wrap:anywhere} dd{margin:0;text-align:right;font-weight:600;color:#F7EEE6;min-width:0;overflow-wrap:anywhere}
  dd small{display:block;font-weight:400;font-size:14px;color:rgba(247,238,230,.72)} .btn.ember{margin-top:20px} ol.how{margin-top:24px} .note{font-size:15px;margin-top:18px}
  .scan{display:flex;gap:20px;align-items:center;margin-top:24px;padding:18px;border-radius:20px;background:rgba(255,255,255,.07);box-shadow:inset 0 0 0 1px rgba(255,255,255,.12)}
  .scan p{margin:0} .scan b{display:block;color:#F7EEE6;font-weight:600} .qr{flex:none;width:148px;height:148px;border-radius:14px;background:#F7EEE6}
  @media(max-width:420px){.scan{flex-direction:column;align-items:flex-start}}
</style>`;

pagesRouter.get("/showdown/:code", (req, res) => {
  const code = req.params.code.replace(/[^A-Za-z0-9]/g, "").slice(0, 6).toUpperCase();
  res.type("html").send(brandPage("Pick a place with friends", `
<p class="kick">Pick with friends</p>
<h1>Where are we <span class="hot">going?</span></h1>
<p>Your friend wants to pick a place with you. Everyone swipes on the same spots, and the group lands on a winner in about two minutes.</p>
<a class="btn ember" href="yournextspot://showdown/${code}">Join the game</a>
<a class="btn glass" href="${storeLink("showdown")}">Get Chili on the App Store</a>
<ol class="how">
<li><span>No Chili yet? Get it from the App Store. It's free.</span></li>
<li><span>Come back and tap this link again, or type <span class="code">${code}</span> under "Got a code?" in Chili.</span></li>
</ol>`, `<meta name="robots" content="noindex"><meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}, app-argument=yournextspot://showdown/${code}${APP_CLIP_BUNDLE_ID ? `, app-clip-bundle-id=${APP_CLIP_BUNDLE_ID}, app-clip-display=card` : ""}">`));
});

const KIND: Record<string, string> = { restaurant: "Restaurant", coffee: "Café", bar: "Bar" };
const VERDICT: Record<number, string> = { 5: "Obsessed", 4: "Would go back" };

/**
 * A person's public best-spots page, only while they've turned it on in the app (publicList), their account
 * isn't private and people may see their visits. Otherwise it answers like a page that was never there. Their top 10 places
 * with name, type and area. Never dates, notes, photos or companions, and no friend code: an invite link makes
 * people friends straight away, and this page may be posted where strangers see it.
 */
pagesRouter.get("/u/:code", async (req, res) => {
  const code = req.params.code.replace(/[^A-Za-z0-9]/g, "").slice(0, 14).toUpperCase();
  const ip = req.ip || "unknown";
  const owner = inviteMisses.allowed(ip)
    ? await prisma.user.findFirst({
        where: { OR: [{ friendCode: code }, { inviteCode: code }] },
        select: { id: true, displayName: true, publicList: true, shareVisits: true, account: true, bannedAt: true },
      }).catch(() => null)
    : null;
  const unavailable = () => {
    inviteMisses.hit(ip);
    res.status(404).set("Cache-Control", "no-store").type("html").send(page("Chili", `
<h1>This list isn't public</h1>
<p>Its owner may have made it private. Chili keeps every restaurant, café and bar you love, and your own best spots.</p>
<a class="btn" href="${storeLink("list")}">Get Chili on the App Store</a>`, `<meta name="robots" content="noindex"><meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`));
  };
  if (!owner?.publicList || !owner.shareVisits || owner.account === "private" || owner.bannedAt) return unavailable();

  const visits = await prisma.visitEntry.findMany({
    where: { userId: owner.id, verdict: { not: null }, justMe: false, ...NOT_REPORTED },
    select: {
      ...saidSelect, applePlaceId: true, customName: true, customCuisine: true, customArea: true,
      city: true, lat: true, lng: true, verdict: true,
      spot: { select: { name: true, category: true, area: true } },
    },
    orderBy: latestFirst,
    take: 5000,
  });
  const best = bestPlaces(visits.filter((v) => v.customName || v.spot), 10);
  const firstName = owner.displayName?.trim().split(/\s+/)[0];
  const first = firstName ? esc(firstName) : null;
  const title = first ? `${first}'s best spots` : "Best spots";
  const cities = [...new Set(best.map((b) => b.visit.city).filter((c): c is string => Boolean(c)))].slice(0, 3).map(esc);
  const where = cities.length ? ` in ${cities.length > 1 ? `${cities.slice(0, -1).join(", ")} and ${cities.at(-1)}` : cities[0]}` : "";
  const desc = best.length
    ? `${best.length === 10 ? "Top 10" : "Favourite"} restaurants, cafés and bars${where}, on Chili.`
    : "No favourites picked yet.";

  const rows = best.map((b, i) => {
    const v = b.visit;
    const name = v.customName ?? v.spot?.name ?? "";
    const kind = KIND[v.customCategory ?? v.spot?.category ?? ""] ?? "";
    const area = [v.customArea ?? v.spot?.area, v.city].filter(Boolean).join(", ");
    const line = [v.customCuisine || kind, area].filter(Boolean).map((t) => esc(String(t))).join(" · ");
    const maps = v.lat != null && v.lng != null
      ? `https://maps.apple.com/?q=${encodeURIComponent(name)}&ll=${v.lat},${v.lng}`
      : `https://maps.apple.com/?q=${encodeURIComponent([name, v.city].filter(Boolean).join(" "))}`;
    return `<li><span class="n">${i + 1}</span><a class="what" href="${esc(maps)}"><b>${esc(name)}</b><span>${line}</span></a>`
      + `<span class="tag">${VERDICT[b.best] ?? ""}</span></li>`;
  }).join("\n");

  const base = `${req.protocol === "http" && req.get("x-forwarded-proto") !== "https" ? "http" : "https"}://${req.get("host")}`;
  const meta = `
<meta name="robots" content="noindex">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${desc}">
<meta property="og:image" content="${base}/og/invite.png">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:type" content="website"><meta property="og:url" content="${base}/u/${code}">
<meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`;
  res.set("Cache-Control", "public, max-age=60").type("html").send(page(title, `
<h1>${title}</h1>
<p class="muted">${desc}</p>
${best.length ? `<ol class="spots">\n${rows}\n</ol>` : `<p>${first ? `${first} hasn't` : "They haven't"} rated any spots highly yet. Check back soon.</p>`}
<a class="btn" href="${storeLink("list")}">Make your own list on Chili</a>
<p class="muted" style="margin-top:22px">Chili keeps every restaurant, café and bar you've been to, and the ones worth going back to.</p>`, meta));
});
