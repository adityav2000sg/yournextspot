import assert from "node:assert/strict";
import test from "node:test";
import { credsFrom } from "../server/src/lib/creds.ts";
import { GUIDE_ENTRIES, cityKey, guideEntriesFor, matchGuide } from "../server/src/lib/guide.ts";

const v = (name: string, kind: string, city: string, date = "2026-03-01") => ({
  customName: name, customCategory: kind, city, visitDate: new Date(`${date}T12:00:00Z`), applePlaceId: null,
});

/** Places on a list (and only that list's group), one per name, for building visits. */
function onlyOn(group: string, kind: string, n: number) {
  const out: { name: string; city: string }[] = [];
  const seen = new Set<string>();
  for (const e of GUIDE_ENTRIES) {
    if ((e.list.group ?? e.list.id) !== group || e.kind !== kind) continue;
    const name = e.name.split("/")[0].trim();
    const all = guideEntriesFor(name, kind, e.city);
    if (all.some((x) => (x.list.group ?? x.list.id) !== group)) continue;
    const k = `${name}|${cityKey(e.city)}`;
    if (seen.has(k)) continue;
    seen.add(k);
    out.push({ name, city: e.city });
    if (out.length === n) break;
  }
  assert.equal(out.length, n, `need ${n} ${kind}s only on ${group}`);
  return out;
}

test("no list places, no creds", () => {
  assert.deepEqual(credsFrom([]), []);
  assert.deepEqual(credsFrom([v("Somewhere Nobody Ranked", "bar", "Singapore")]), []);
});

test("one bar off a list says which one", () => {
  const [bar] = onlyOn("asia-bars-2026", "bar", 1);
  const creds = credsFrom([v(bar.name, "bar", bar.city)]);
  const c = creds.find((x) => x.key === "bars")!;
  assert.equal(c.title, "Bar-curious");
  assert.equal(c.level, 1);
  assert.equal(c.fact, `One bar off the best-of lists: ${bar.name}, ${bar.city}.`);
});

test("three bars climb a rung and name the list most of them came from", () => {
  const bars = onlyOn("asia-bars-2026", "bar", 3);
  const c = credsFrom(bars.map((b) => v(b.name, "bar", b.city))).find((x) => x.key === "bars")!;
  assert.equal(c.title, "Cocktail critic");
  assert.equal(c.count, 3);
  assert.match(c.fact, /^3 bars off the best-of lists, /);
  assert.ok(c.lists[0].been >= c.lists[c.lists.length - 1].been);
});

test("going back to the same bar counts once", () => {
  const [bar] = onlyOn("asia-bars-2026", "bar", 1);
  const c = credsFrom([v(bar.name, "bar", bar.city), v(bar.name, "bar", bar.city, "2026-04-01")]).find((x) => x.key === "bars")!;
  assert.equal(c.count, 1);
});

test("Chili's own picks don't earn creds", () => {
  const [pick] = onlyOn("chili-picks", "bar", 1);
  assert.deepEqual(credsFrom([v(pick.name, "bar", pick.city)]), []);
});

test("list places in three cities make you a jet-lagged gourmand", () => {
  const c = credsFrom([v("Kjolle", "restaurant", "Lima"), v("Khufu's", "restaurant", "Giza"), v("Orfali Bros", "restaurant", "Dubai Marina")])
    .find((x) => x.key === "globe")!;
  assert.equal(c.title, "Jet-lagged gourmand");
  assert.equal(c.fact, "Best-of lists ticked in 3 cities.");
});

test("three MICHELIN-starred rooms make a star collector, ranked above first-rung creds", () => {
  const stars = onlyOn("michelin-sg-2026", "restaurant", 3);
  const creds = credsFrom(stars.map((s) => v(s.name, "restaurant", s.city)));
  const c = creds.find((x) => x.key === "stars")!;
  assert.equal(c.title, "Star collector");
  assert.equal(creds[0].level >= creds[creds.length - 1].level, true);
});

test("the new world lists match, with local area names", () => {
  assert.ok(guideEntriesFor("Kjolle", "restaurant", "Lima").some((e) => e.list.id === "latam-restaurants-2026"));
  assert.ok(matchGuide("Kjolle", "restaurant", "Miraflores"));
  assert.ok(guideEntriesFor("Khufu's", "restaurant", "Giza").some((e) => e.list.id === "mena-restaurants-2026"));
  assert.ok(guideEntriesFor("Orfali Bros", "restaurant", "Dubai Marina").some((e) => e.list.id === "mena-restaurants-2026"));
  assert.ok(guideEntriesFor("Uliassi", "restaurant", "Senigallia").some((e) => e.list.id === "world-restaurants-51-2026"));
  assert.equal(cityKey("Miraflores"), cityKey("Lima"));
  assert.equal(cityKey("CABA"), cityKey("Buenos Aires"));
});
