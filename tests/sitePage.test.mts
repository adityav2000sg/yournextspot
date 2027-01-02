import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { sitePage } from "../server/src/routes/sitePage.ts";

const dir = new URL("../server/assets/site/", import.meta.url);
const made = (f: string, next = true, merch = true) => sitePage(fs.readFileSync(new URL(f, dir), "utf8"), { url: "https://x.test/", image: "https://x.test/og.jpg", campaign: "site", qr: "<svg></svg>", next, merch });

for (const f of ["index.html", "merch.html"]) for (const next of [true, false]) {
  test(`${f}${next ? "" : " before 1.3.6"}: every address works on the server and every file exists`, () => {
    const html = made(f, next);
    assert.doesNotMatch(html, /href="(index|merch)\.html"|(src="|poster="|srcset="|href="|url\()(img|fonts|site)[/.]/);
    assert.doesNotMatch(html, /<!--(head|links|qr|if|end)/);
    assert.match(html, /apps\.apple\.com\/app\/id\d+\?pt=\d+&amp;ct=site/);
    for (const [, p] of html.matchAll(/(?:src="|srcset="|href="|url\()\/site\/([^")?]+)/g)) if (!p.includes("${")) assert.ok(fs.existsSync(new URL(p, dir)), p);
  });
}
test("merch sells nothing until Boss says so", () => {
  assert.doesNotMatch(made("merch.html"), /checkout|add to (cart|bag)|[$₹€£]\s?\d|AED/i);
});
test("Pro costs what the App Store charges", () => {
  const plan = JSON.stringify([...made("index.html").matchAll(/data-sum="\$([\d.]+)" data-per="a (\w+)"/g)].map((m) => [m[1], m[2]]));
  assert.equal(plan, '[["49.99","year"],["5.99","month"]]'); // Boss, 29 Dec 2026; the same as ChiliPro.storekit
  assert.doesNotMatch(made("index.html"), /29\.99|3\.99|2\.50/);
});
test("before 1.3.6 the page says what people can't have yet", () => {
  const h = made("index.html", false, false);
  assert.doesNotMatch(h, /Try Pro|data-go="plan"|tick them off|[Mm]erch/);
  assert.equal(h.match(/Coming in the next update/g)?.length, 3);
  const n = made("index.html", true, false);
  assert.match(n, /Try Pro/); assert.doesNotMatch(n, /next update|[Mm]erch/);
});
