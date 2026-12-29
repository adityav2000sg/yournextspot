import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { canLetter, letteredPoster } from "../server/src/lib/cardFace.js";

const art = fs.readFileSync(new URL("../server/assets/pass/cards-2/first-poster@2x.png", import.meta.url));

test("our font is used only for names it can write whole", () => {
  for (const n of ["Sam Tan", "Zoë O'Brien", "Nguyễn Thị Ánh", "Łukasz Żak"]) assert.ok(canLetter(n), n);
  for (const n of ["محمد", "陈伟", "Sam 🍜", ""]) assert.ok(!canLetter(n), n);
});

test("the lettered poster keeps the art's size, for short and very long names", () => {
  for (const n of ["Sam", "Maximiliana Wolfeschlegelsteinhausenbergerdorff the Third of <Somewhere> & Co"]) {
    const png = letteredPoster(art, n, "24 spots", [52, 9, 12]);
    assert.equal(png.readUInt32BE(16), art.readUInt32BE(16));
    assert.equal(png.readUInt32BE(20), art.readUInt32BE(20));
    assert.ok(!png.equals(art));
  }
});
