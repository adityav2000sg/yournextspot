import assert from "node:assert/strict";
import test from "node:test";
import { isObjectionable } from "../server/src/lib/wordFilter.ts";
test("the word filter blocks slurs and abuse, not food talk", () => {
  for (const ok of ["Damn this laksa was good", "Scunthorpe fish and chips", "The spicy chicken", "cocoon cafe", "sushi at Kikeya", "Raper street bakery?", "Shit hot ramen"]) assert.equal(isObjectionable(ok), false, ok);
  for (const bad of ["you f4ggot", "n i g g e r", "kill yourself", "KYS", "kys!", "what a cuuuunt", "you're a whore"]) assert.equal(isObjectionable(bad), true, bad);
});

test("the word filter reads the app's other languages and Arabic, and leaves food alone in all of them", () => {
  const say = (b64: string) => Buffer.from(b64, "base64").toString("utf8");
  for (const ok of ["de puta madre este sitio", "Tomate y metate", "carne de veado", "Pedal bar", "kurczak pycha", "Kosovo grill", "Kos Island", "Mata Atlantica", "viaducto", "كسرة خبز", "كشري التحرير", "شاورما وكنافة", "كس كس مغربي", "مطعم الشرفة", "قهوة عربية"]) assert.equal(isObjectionable(ok), false, ok);
  // Encoded, like the list itself.
  for (const bad of ["wqFNw6F0YXRlIQ==", "aGlqbyBkZSBwdXRh", "dmFpIHNlIG1hdGFy", "emFiaWogc2nEmQ==", "2YrYpyDYtNmO2LHZhdmI2LfYqQ==", "2KfZgtiq2YQg2YbZgdiz2YM=", "2KfYqNmGINin2YTZgtit2KjYqQ==", "2LTYsdmF2YjZiNmI2YjYt9ip", "a29zb21haw=="]) assert.equal(isObjectionable(say(bad)), true, bad);
});
