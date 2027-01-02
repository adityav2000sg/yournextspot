import express, { Router, type Request } from "express";
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import QRCode from "qrcode";
import { env } from "../env.js";
import { appVersionStatus, newer } from "../lib/appVersion.js";
import { APP_STORE_ID, storeLink } from "./pages.js";

/**
 * Chili's own website: / and, once Boss says so, /merch. The pages are plain files in assets/site; here they get their
 * real addresses, the App Store campaign, the link preview and the code to scan.
 *
 * What a page says depends on what people can download today. Parts between <!--if next--> and <!--end--> show once 1.3.6
 * is on the App Store, parts under <!--if now--> only until then, and the server notices by itself (lib/appVersion.ts).
 */
export const siteRouter = Router();
const dir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/site");
const NEXT = "1.3.6";
/** Off until a hoodie is chosen: no link to it anywhere, and /merch goes to the first page. */
const MERCH = false;
/** Chili's own address. Invite links stay on PUBLIC_WEB_BASE: the iPhone app opens only those. */
const OWN = ["joinchili.app", "www.joinchili.app"];
const own = (req: Request) => OWN.includes((req.get("host") ?? "").toLowerCase());
const base = (req: Request) => (own(req) ? `https://${OWN[0]}` : env.publicWebBase || `https://${req.get("host")}`);
const LINKS = `<a href="/best">Best places by city</a><a href="/press">Press</a><a href="/support">Support</a><a href="/privacy">Privacy</a><a href="/terms">Terms</a>`;

export type Parts = { next: boolean; merch: boolean };
/** Keeps the parts that are true today. */
export const keep = (html: string, on: Parts) =>
  html.replace(/<!--if (next|now|merch)-->(.*?)<!--end-->/gs, (_m, k: string, part: string) => ((k === "now" ? !on.next : on[k as keyof Parts]) ? part : ""));

/** The page's file with the addresses it has on the server. `campaign` is what App Store Connect shows for its downloads. */
export function sitePage(html: string, o: { url: string; image: string; campaign: string; qr: string } & Parts): string {
  html = keep(html, o);
  const title = /<title>(.*?)<\/title>/.exec(html)?.[1] ?? "Chili";
  const desc = /<meta name="description" content="(.*?)">/.exec(html)?.[1] ?? "";
  const head = `<link rel="canonical" href="${o.url}"><meta property="og:site_name" content="Chili"><meta property="og:type" content="website">
<meta property="og:title" content="${title}"><meta property="og:description" content="${desc}"><meta property="og:url" content="${o.url}">
<meta property="og:image" content="${o.image}"><meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}"><link rel="apple-touch-icon" href="/brand/icon-2027.jpg">`;
  return html
    .replace("<!--head-->", () => head).replace("<!--links-->", LINKS).replace(/<!--qr-->.*?(?=<span>)/s, () => o.qr)
    .replaceAll('href="index.html"', 'href="/"').replaceAll('href="merch.html"', 'href="/merch"')
    .replaceAll("https://apps.apple.com/app/id6843389615", storeLink(o.campaign).replaceAll("&", "&amp;"))
    .replace(/(src="|poster="|srcset="|href="|url\()(img\/|fonts\/|site\.)/g, "$1/site/$2")
    .replace(/\/site\/site\.(css|js)"/g, `/site/site.$1?v=${stamp}"`);
}

/** So a phone that was here before gets the new look together with the new page. */
const stamp = createHash("sha1").update(["site.css", "site.js"].map((f) => fs.readFileSync(path.join(dir, f), "utf8")).join("")).digest("hex").slice(0, 8);

const files: Record<string, { file: string; campaign: string }> = { "/": { file: "index.html", campaign: "site" }, "/merch": { file: "merch.html", campaign: "site-merch" } };
for (const [at, p] of Object.entries(files)) {
  siteRouter.get(at, async (req, res, next) => {
    if (own(req) && req.get("host")!.toLowerCase() !== OWN[0]) return res.redirect(301, `https://${OWN[0]}${req.originalUrl}`);
    if (at === "/merch" && !MERCH) return res.redirect(302, "/");
    const f = path.join(dir, p.file);
    if (!fs.existsSync(f)) return next();
    const live = appVersionStatus().storeVersion;
    const qr = await QRCode.toString(storeLink("site-scan"), { type: "svg", margin: 0, color: { dark: "#6D0E22", light: "#0000" } });
    res.set("Cache-Control", "public, max-age=300").type("html")
      .send(sitePage(fs.readFileSync(f, "utf8"), { url: `${base(req)}${at}`, image: `${base(req)}/site/img/og.jpg`, campaign: p.campaign, qr, next: live !== null && !newer(NEXT, live), merch: MERCH }));
  });
}
// The pages themselves are only at their own addresses.
siteRouter.use("/site", (req, res, next) => (req.path.endsWith(".html") ? res.redirect(302, "/") : next()), express.static(dir, { index: false, redirect: false, maxAge: "1h" }));
