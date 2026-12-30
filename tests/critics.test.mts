import { test } from "node:test";
import assert from "node:assert/strict";
import { critics } from "../server/src/lib/critics.ts";
import { GUIDE_LISTS } from "../server/src/data/guides.ts";

const of = (name: string, kind: string, city: string) => critics({ name, kind, city });

test("a place on best lists names them, strongest first", () => {
  const a = of("Jigger & Pony", "bar", "Singapore");
  assert.equal(a.lists[0].title, "The World's 50 Best Bars 2026");
  assert.ok(a.lists.some((l) => l.id === "asia-bars-2026"));
  assert.equal(a.covered, true);
});

test("one list in several parts, or the same list twice, counts once", () => {
  const groups = new Map(GUIDE_LISTS.map((l) => [l.id, l.group ?? l.id]));
  for (const [n, k, c] of [["Jigger & Pony", "bar", "Singapore"], ["Apartment Coffee", "coffee", "Singapore"], ["Odette", "restaurant", "Singapore"]]) {
    const g = of(n, k, c).lists.map((l) => groups.get(l.id));
    assert.equal(new Set(g).size, g.length, n);
  }
});

test("local favourites and Chili's own picks are not critics", () => {
  const ours = new Set(GUIDE_LISTS.filter((l) => l.local || l.id.startsWith("chili-picks")).map((l) => l.id));
  let looked = 0;
  for (const l of GUIDE_LISTS.filter((l) => ours.has(l.id))) for (const row of l.rows.trim().split("\n")) {
    const [, names, city] = row.split("|").map((s) => s.trim());
    if (!names || !city) continue;
    looked++;
    assert.ok(of(names.split("/")[0].trim(), l.kind, city).lists.every((x) => !ours.has(x.id)), names);
  }
  assert.ok(looked > 100);
});

test("nowhere the lists don't know says a place was missed", () => {
  assert.deepEqual(of("Mum's Kitchen Table", "restaurant", "Singapore"), { lists: [], covered: true });
  assert.deepEqual(of("Mum's Kitchen Table", "restaurant", "Ouagadougou"), { lists: [], covered: false });
  assert.deepEqual(of("Mum's Kitchen Table", "restaurant", ""), { lists: [], covered: false });
});
