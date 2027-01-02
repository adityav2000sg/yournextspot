import express, { Router, type Request } from "express";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import QRCode from "qrcode";
import { env } from "../env.js";
import { APP_STORE_ID, storeLink } from "./pages.js";

/**
 * Chili's own website: / and /merch. The pages are plain files in assets/site, so they open from disk as they are;
 * here they only get their real addresses, the App Store campaign, the link preview and the code to scan.
 * Nothing on them sells anything yet.
 */
export const siteRouter = Router();
const dir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/site");
const base = (req: Request) => env.publicWebBase || `https://${req.get("host")}`;
const LINKS = `<a href="/best">Best places by city</a><a href="/press">Press</a><a href="/support">Support</a><a href="/privacy">Privacy</a><a href="/terms">Terms</a>`;

/** The page's file with the addresses it has on the server. `campaign` is what App Store Connect shows for its downloads. */
export function sitePage(html: string, o: { url: string; image: string; campaign: string; qr: string }): string {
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
    .replace(/(src="|href="|url\()(img\/|fonts\/|site\.)/g, "$1/site/$2");
}

const files: Record<string, { file: string; campaign: string }> = { "/": { file: "index.html", campaign: "site" }, "/merch": { file: "merch.html", campaign: "site-merch" } };
for (const [at, p] of Object.entries(files)) {
  siteRouter.get(at, async (req, res, next) => {
    const f = path.join(dir, p.file);
    if (!fs.existsSync(f)) return next();
    const qr = await QRCode.toString(storeLink("site-scan"), { type: "svg", margin: 0, color: { dark: "#6D0E22", light: "#0000" } });
    res.set("Cache-Control", "public, max-age=300").type("html")
      .send(sitePage(fs.readFileSync(f, "utf8"), { url: `${base(req)}${at}`, image: `${base(req)}/site/img/og.jpg`, campaign: p.campaign, qr }));
  });
}
siteRouter.use("/site", express.static(dir, { index: false, redirect: false, maxAge: "1h" }));
