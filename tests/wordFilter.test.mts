import assert from "node:assert/strict";
import test from "node:test";
import { isObjectionable } from "../server/src/lib/wordFilter.ts";
test("the word filter blocks slurs and abuse, not food talk", () => {
  for (const ok of ["Damn this laksa was good", "Scunthorpe fish and chips", "The spicy chicken", "cocoon cafe", "sushi at Kikeya", "Raper street bakery?", "Shit hot ramen"]) assert.equal(isObjectionable(ok), false, ok);
  for (const bad of ["you f4ggot", "n i g g e r", "kill yourself", "KYS", "what a cuuuunt", "you're a whore"]) assert.equal(isObjectionable(bad), true, bad);
});
