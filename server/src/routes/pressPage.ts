import { Router, type Request } from "express";
import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { sgDay, addDays } from "../lib/growthDays.js";
import { pressTiles, weekGrowth, type PressCounts } from "../lib/pressNumbers.js";
import { APP_STORE_ID, brandPage, esc } from "./pages.js";
import { storeLink } from "./publicPages.js";

/**
 * /press: "Chili in numbers" for journalists, investors and anyone writing about Chili. Live counts (each shown
 * only past its floor, see pressNumbers.ts), the founder, a fact sheet and press assets. Counts only: no names,
 * places or visits of any user.
 */
export const pressRouter = Router();

const FOUNDER = process.env.PRESS_FOUNDER ?? "Aditya Vaidya";
const PRESS_EMAIL = process.env.PRESS_EMAIL ?? process.env.SUPPORT_EMAIL ?? "hello@yournextspot.app";

let cache: { at: number; counts: PressCounts } | null = null;

async function pressCounts(): Promise<PressCounts> {
  if (cache && Date.now() - cache.at < 10 * 60_000) return cache.counts;
  const weekAgo = addDays(sgDay(), -7);
  const [people, visits, places, friendships, past] = await Promise.all([
    prisma.user.count(),
    prisma.visitEntry.count(),
    prisma.$queryRaw<{ cities: number; countries: number }[]>`
      SELECT COUNT(DISTINCT lower(trim(city)))::int AS cities, COUNT(DISTINCT upper(trim(country)))::int AS countries
      FROM "VisitEntry" WHERE city IS NOT NULL AND city <> ''`,
    prisma.friendship.count({ where: { status: "accepted" } }),
    prisma.growthDay.findUnique({ where: { day: weekAgo } }),
  ]);
  const pastUsers = (past?.data as { users?: number } | null)?.users ?? 0;
  const counts = { people, visits, cities: places[0]?.cities ?? 0, countries: places[0]?.countries ?? 0, friendships, peopleWeekAgo: pastUsers };
  cache = { at: Date.now(), counts };
  return counts;
}

const css = `<style>
.stats{display:grid;grid-template-columns:1fr 1fr}
h2{font-family:Bric,-apple-system,sans-serif;font-weight:600;font-size:24px;margin:36px 0 10px;color:#F7EEE6}
dl.facts{margin:0;display:grid;grid-template-columns:auto 1fr;gap:10px 18px;font-size:16px}
dl.facts dt{color:rgba(247,238,230,.55)} dl.facts dd{margin:0;color:#F7EEE6}
.rise{display:inline-block;margin-top:6px;padding:6px 12px;border-radius:14px;background:rgba(240,67,58,.16);color:#FF9A6E;font-weight:600;font-size:15px}
a.inline{color:#FF9A6E}
</style>`;

pressRouter.get("/press", async (req: Request, res) => {
  const c = await pressCounts().catch(() => null);
  const tiles = c ? pressTiles(c) : [];
  const rise = c ? weekGrowth(c) : null;
  const base = env.publicWebBase || `https://${req.get("host")}`;
  const numbers = tiles.length
    ? `<div class="stats">${tiles.map((t) => `<div><b>${esc(t.value)}</b><span>${esc(t.label)}</span></div>`).join("")}</div>${rise ? `<span class="rise">${esc(rise)}</span>` : ""}
<p style="margin-top:12px;font-size:14px">Live from Chili's servers, updated every few minutes.</p>`
    : "";
  const desc = "Chili is a free app for ranking the restaurants, cafés and bars you love, and finding your next one through friends and the lists that matter.";
  res.set("Cache-Control", "public, max-age=300").type("html").send(brandPage("Chili press kit", `
<p class="kick">Press</p>
<h1>Chili <span class="hot">in numbers</span></h1>
<p>${esc(desc)}</p>
${numbers}
<h2>The story</h2>
<p>Chili was started by ${esc(FOUNDER)} in Singapore, who wanted one place to remember every spot worth going back to and to see where friends actually go. Instead of star ratings it asks one honest question, would you go back, and builds your own ranking from the answers.</p>
<p>It came to the App Store in December 2026 and works in any city: log with friends, split the bill, bring your history across in minutes, and see how your taste matches your friends'.</p>
<h2>Fact sheet</h2>
<dl class="facts">
<dt>Founder</dt><dd>${esc(FOUNDER)}</dd>
<dt>Based in</dt><dd>Singapore</dd>
<dt>Launched</dt><dd>December 2026</dd>
<dt>Platforms</dt><dd>iPhone and iPad</dd>
<dt>Price</dt><dd>Free, no ads</dd>
<dt>Covers</dt><dd>Restaurants, cafés and bars, anywhere</dd>
<dt>Guides</dt><dd>MICHELIN Guide stars and The World's 50 Best lists, next to friends' picks</dd>
</dl>
<h2>Assets</h2>
<p><a class="inline" href="/brand/icon.jpg" download>App icon</a> · <a class="inline" href="/og/invite.jpg" download>Share image</a> · <a class="inline" href="/best">City guides</a></p>
<h2>Contact</h2>
<p>For interviews, data or early access, email <a class="inline" href="mailto:${esc(PRESS_EMAIL)}">${esc(PRESS_EMAIL)}</a>.</p>
<a class="btn ember" href="${storeLink("press")}">Get Chili on the App Store</a>`, css + `
<meta property="og:site_name" content="Chili"><meta property="og:title" content="Chili in numbers"><meta property="og:description" content="${esc(desc)}">
<meta property="og:type" content="website"><meta property="og:url" content="${base}/press"><meta property="og:image" content="${base}/og/invite.jpg">
<meta name="twitter:card" content="summary_large_image"><meta name="description" content="${esc(desc)}">
<link rel="canonical" href="${base}/press"><meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`));
});
