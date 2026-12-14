import assert from "node:assert/strict";
import test from "node:test";
import { rankPhotos } from "../server/src/lib/photoPick.ts";

test("the cover skips a small square logo for a big landscape photo", () => {
  const photos = [
    { name: "logo", widthPx: 600, heightPx: 600 },
    { name: "menu", widthPx: 1200, heightPx: 1800 },
    { name: "room", widthPx: 4032, heightPx: 3024 },
    { name: "plate", widthPx: 1600, heightPx: 1200 },
  ];
  const ranked = rankPhotos(photos).map((p) => p.name);
  assert.equal(ranked[0], "room");
  assert.equal(ranked[1], "plate");
  assert.equal(ranked.at(-1), "logo");
});

test("Google's order wins among equally good photos", () => {
  const photos = [1, 2, 3].map((i) => ({ name: `p${i}`, widthPx: 4000, heightPx: 3000 }));
  assert.deepEqual(rankPhotos(photos).map((p) => p.name), ["p1", "p2", "p3"]);
});
