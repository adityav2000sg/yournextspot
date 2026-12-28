import type { VenuePage } from "../data/venuePages.js";
import { APP_STORE_ID, brandPage, esc } from "../routes/pages.js";

const css = `<style>
.tags{display:flex;flex-wrap:wrap;gap:8px;margin:22px 0 4px}
.tags span{padding:9px 14px;border-radius:18px;background:rgba(255,255,255,.07);color:#F7EEE6;font-size:15px}
dl{margin:26px 0 0} dl div{padding:14px 0;border-top:1px solid rgba(255,236,220,.10)}
dt{font-size:14px;color:rgba(247,238,230,.6)} dd{margin:2px 0 0;font-size:17px;color:#F7EEE6} dd a{color:#FF9A6E;text-decoration:none}
.note{padding:14px 16px;border-radius:16px;background:rgba(240,67,58,.14);color:#F7EEE6;font-size:15px;margin:0 0 26px}
</style>`;

/** A café's free page on Chili. A preview says it's a preview and stays out of search until the café says yes. */
export function venuePageHtml(v: VenuePage, base: string, store: string): string {
  const live = v.status === "live";
  const url = `${base}/cafe/${v.slug}`;
  const maps = `https://maps.apple.com/?q=${encodeURIComponent(`${v.name}, ${v.address}`)}`;
  const title = esc(`${v.name}, ${v.area}`);
  const desc = esc(`${v.line} ${v.known.join(", ")}.`);
  const row = (k: string, val: string) => `<div><dt>${k}</dt><dd>${val}</dd></div>`;
  const site = v.website.replace(/^https:\/\/(www\.)?/, "").replace(/\/$/, "");
  return brandPage(title, `
${live ? "" : `<p class="note">Preview, made by Chili for ${esc(v.name)}. It isn't listed anywhere. It goes public only if the café says yes.</p>`}
<p class="kick">${esc(v.area)}, Dubai</p>
<h1><span class="hot">${esc(v.name)}</span></h1>
<p>${esc(v.line)}</p>
<div class="tags">${v.known.map((k) => `<span>${esc(k)}</span>`).join("")}</div>
<a class="btn ember" href="${esc(maps)}">Directions</a>
<a class="btn glass" href="${esc(store)}">Been here? Rate it on Chili</a>
<dl>
${row("Address", esc(v.address))}
${v.hours ? row("Open", esc(v.hours)) : ""}
${v.phone ? row("Call", `<a href="tel:${v.phone.replace(/\s/g, "")}">${esc(v.phone)}</a>`) : ""}
${v.instagram ? row("Instagram", `<a href="https://www.instagram.com/${esc(v.instagram)}/">@${esc(v.instagram)}</a>`) : ""}
${row("Website", `<a href="${esc(v.website)}">${esc(site)}</a>`)}
</dl>`, `${css}
<meta property="og:site_name" content="Chili"><meta property="og:title" content="${title}"><meta property="og:description" content="${desc}">
<meta property="og:type" content="website"><meta property="og:url" content="${url}"><meta property="og:image" content="${base}/og/invite.jpg">
<meta name="description" content="${desc}">
${live ? `<link rel="canonical" href="${url}">` : `<meta name="robots" content="noindex">`}
<meta name="apple-itunes-app" content="app-id=${APP_STORE_ID}">`);
}
