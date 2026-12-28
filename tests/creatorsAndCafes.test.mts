import assert from "node:assert/strict";
import test from "node:test";
import { foundingGrant, giftedPro } from "../server/src/lib/foundingCreators.ts";
import { VENUE_PAGES, venuePage } from "../server/src/data/venuePages.ts";
import { venuePageHtml } from "../server/src/lib/venuePageHtml.ts";

const list = [{ username: "mei.eats", until: "2027-12-31" }];
const now = Date.parse("2027-01-05T00:00:00Z");

test("a founding creator gets Pro to the end of the gift, and nobody else does", () => {
  assert.ok(foundingGrant("Mei.Eats", list));
  assert.equal(foundingGrant("mei", list), null);
  assert.equal(foundingGrant(null, list), null);
  assert.equal(giftedPro({ username: "mei.eats" }, now, list)?.toISOString(), "2027-12-31T23:59:59.000Z");
  assert.equal(giftedPro({ username: "someone" }, now, list), null);
});

test("the gift never shortens Pro someone pays for, and ends when it says", () => {
  assert.equal(giftedPro({ username: "mei.eats", proUntil: new Date("2028-03-01") }, now, list), null);
  assert.equal(giftedPro({ username: "mei.eats" }, Date.parse("2028-01-02"), list), null);
});

test("café pages: unique links, previews stay out of search and say what they are", () => {
  assert.equal(new Set(VENUE_PAGES.map((v) => v.slug)).size, VENUE_PAGES.length);
  assert.equal(venuePage("nope"), null);
  for (const v of VENUE_PAGES) {
    assert.match(v.slug, /^[a-z0-9-]+$/);
    assert.match(v.website, /^https:\/\//);
    const preview = venuePageHtml({ ...v, status: "preview" }, "https://x.test", "https://store.test");
    assert.match(preview, /noindex/);
    assert.match(preview, /Preview/);
    const live = venuePageHtml({ ...v, status: "live" }, "https://x.test", "https://store.test");
    assert.doesNotMatch(live, /noindex|Preview/);
  }
});
