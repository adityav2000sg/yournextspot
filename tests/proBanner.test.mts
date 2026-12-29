import assert from "node:assert/strict";
import test from "node:test";
import { proBannerFrom } from "../server/src/lib/proBanner.ts";

test("the Pro card on Home: there unless switched off, and a slip never breaks it", () => {
  assert.deepEqual(proBannerFrom(undefined, undefined), { on: true });
  assert.deepEqual(["0", " 0 ", "", "1", "off"].map((v) => proBannerFrom(v, undefined).on), [false, false, true, true, true]);
  for (const bad of ["", "{", "null", "7", '"hi"', "[]", '{"en":"Hi"}', '{"en":[]}', '{"en":[["Only a title"],["",""],[1,2],null]}', '{"fr":[["Salut","Ici"]]}']) {
    assert.deepEqual(proBannerFrom("1", bad), { on: true }, bad);
  }
});

test("its words: by language, trimmed, capped, and only whole pairs", () => {
  const b = proBannerFrom(undefined, JSON.stringify({
    en: [["  Ask   Chili ", " Any question,\nany time. ", "extra"], ["No line"], ["T".repeat(60), "é".repeat(100)]],
    "pt-PT": [["Olá", "Pergunta"]], de: [["Hallo", "Du"]],
  }));
  assert.deepEqual(b, { on: true, lines: { en: [["Ask Chili", "Any question, any time."], ["T".repeat(40), "é".repeat(80)]], "pt-PT": [["Olá", "Pergunta"]] } });
  assert.equal(proBannerFrom("0", JSON.stringify({ en: Array(30).fill(["A", "B"]) })).lines?.en?.length, 10);
});
