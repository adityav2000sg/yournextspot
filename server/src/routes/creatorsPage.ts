import { Router, type Request } from "express";
import { env } from "../env.js";
import { APP_STORE_ID, brandPage, esc } from "./pages.js";
import { storeLink } from "./publicPages.js";

/**
 * /creators: anyone who posts about food can ask for the First Edition card and 3 months of Chili Pro. They write to
 * @chili.app themselves, so there is no form here and nothing is stored. Never put a number on First Edition.
 */
export const creatorsRouter = Router();

const DM = "https://ig.me/m/chili.app";

const css = `<style>
.fe{position:relative;width:min(300px,82vw);aspect-ratio:5/7;margin:34px auto 38px;border-radius:19px;overflow:hidden;background:#D6A192;
  box-shadow:0 34px 70px rgba(0,0,0,.6),0 0 90px rgba(240,120,90,.22)}
.fe .art{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;object-position:50% 0}
.fe .logo{position:absolute;left:17px;top:15px;height:24px;width:auto}
.fe .who{position:absolute;right:17px;top:17px;font-weight:600;font-size:14px;line-height:20px;color:#2E070C}
.fe b{position:absolute;left:17px;bottom:44px;font-size:25px;line-height:1.1;font-weight:700;letter-spacing:-.4px;color:#2E070C}
h1,p{text-wrap:pretty} h1{text-wrap:balance}
.sign{margin-top:30px;color:#F7EEE6}
</style>`;

creatorsRouter.get("/creators", (req: Request, res) => {
  const base = env.publicWebBase || `https://${req.get("host")}`;
  const title = "A First Edition card with your name on it";
  const desc = "For people who post about restaurants, cafés and bars: the First Edition card and 3 months of Chili Pro, free.";
  res.set("Cache-Control", "public, max-age=300").type("html").send(brandPage("For creators", `
<p class="kick">For creators</p>
<h1>A First Edition card, <span class="hot">with your name on it.</span></h1>
<p>You always know where to eat. Chili keeps every place you've been, ranks them from your own choices and puts them on a map.</p>
<div class="fe" role="img" aria-label="The First Edition card in rose gold, with a chili red C">
<img class="art" src="/brand/cards2/first-poster@2x.png" alt=""><img class="logo" src="/brand/chili-logo.png" alt=""><span class="who">Your name</span><b>First Edition</b></div>
<p>If you post about restaurants, cafés or bars, I'd like to give you the card and 3 months of Chili Pro, free. You don't have to post anything.</p>
<a class="btn ember" href="${DM}">Message Chili on Instagram</a>
<a class="btn glass" href="${storeLink("creators")}">Get Chili</a>
<ol class="how">
<li><span>Send “First Edition” to @chili.app on Instagram.</span></li>
<li><span>Get Chili and make your account. Open Friends, tap Add friends and send me “Your code”.</span></li>
<li><span>I switch on Chili Pro. Your card arrives with our next update.</span></li>
</ol>
<p class="sign">Aditya, founder of Chili</p>`, css + `
<meta property="og:site_name" content="Chili"><meta property="og:title" content="${esc(title)}"><meta property="og:description" content="${esc(desc)}">
<meta property="og:type" content="website"><meta property="og:url" content="${base}/creators"><meta property="og:image" content="${base}/og/creators.jpg">
<meta name="twitter:card" content="summary_large_image"><meta name="description" content="${esc(desc)}">
<link rel="canonical" href="${base}/creators"><meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`));
});
