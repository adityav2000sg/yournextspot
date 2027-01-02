import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { sitePage } from "../server/src/routes/sitePage.ts";

const dir = new URL("../server/assets/site/", import.meta.url);
const made = (f: string) => sitePage(fs.readFileSync(new URL(f, dir), "utf8"), { url: "https://x.test/", image: "https://x.test/og.jpg", campaign: "site", qr: "<svg></svg>" });

for (const f of ["index.html", "merch.html"]) {
  test(`${f}: every address works on the server and every file exists`, () => {
    const html = made(f);
    assert.doesNotMatch(html, /href="(index|merch)\.html"|(src="|href="|url\()(img|fonts|site)[/.]/);
    assert.doesNotMatch(html, /<!--(head|links|qr)-->/);
    assert.match(html, /apps\.apple\.com\/app\/id\d+\?pt=\d+&amp;ct=site/);
    for (const [, p] of html.matchAll(/(?:src="|href="|url\()\/site\/([^")]+)/g)) if (!p.includes("${")) assert.ok(fs.existsSync(new URL(p, dir)), p);
  });
}
test("merch sells nothing until Boss says so", () => {
  assert.doesNotMatch(made("merch.html"), /checkout|add to (cart|bag)|[$₹€£]\s?\d|AED/i);
});
