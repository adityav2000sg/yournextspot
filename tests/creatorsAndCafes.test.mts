import assert from "node:assert/strict";
import test from "node:test";
import { FOUNDING_CREATORS } from "../server/src/data/foundingCreators.ts";
import { EDITION_SIZE, editionNumber, editionText, foundingGrant, giftedPro } from "../server/src/lib/foundingCreators.ts";
import { VENUE_PAGES, venuePage } from "../server/src/data/venuePages.ts";
import { venuePageHtml } from "../server/src/lib/venuePageHtml.ts";

const list = [{ username: "mei.eats", until: "2027-12-31" }];
const now = Date.parse("2027-01-05T00:00:00Z");

test("a founding creator gets Pro to the end of the gift, and nobody else does", () => {
  assert.ok(foundingGrant({ username: "Mei.Eats" }, list));
  assert.equal(foundingGrant({ username: "mei" }, list), null);
  assert.equal(foundingGrant({ username: null }, list), null);
  assert.equal(giftedPro({ username: "mei.eats" }, now, list)?.toISOString(), "2027-12-31T23:59:59.000Z");
  assert.equal(giftedPro({ username: "someone" }, now, list), null);
});

test("a code works as well as a username, whichever of the two codes it is", () => {
  const codes = [{ code: "AB12CD", until: "2027-12-31" }];
  assert.ok(foundingGrant({ friendCode: "ab12cd" }, codes));
  assert.ok(foundingGrant({ friendCode: "ZZZZZZ", inviteCode: "AB12CD" }, codes));
  assert.equal(foundingGrant({ username: "ab12cd", friendCode: "ZZZZZZ" }, codes), null);
  assert.equal(foundingGrant({}, codes), null);
  assert.ok(giftedPro({ friendCode: "AB12CD" }, now, codes));
});

test("First Edition numbers follow the list and stop at 50", () => {
  const people = Array.from({ length: 51 }, (_, i) => ({ username: `p${i + 1}`, until: "2027-12-31" }));
  assert.equal(editionNumber({ username: "P1" }, people), 1);
  assert.equal(editionNumber({ username: "p50" }, people), 50);
  assert.equal(editionNumber({ username: "p51" }, people), null);
  assert.equal(editionNumber({ username: "nobody" }, people), null);
  assert.equal(editionText(1), "01 of 50");
  assert.ok(FOUNDING_CREATORS.length <= EDITION_SIZE);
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
