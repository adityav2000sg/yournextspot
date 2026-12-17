import { test } from "node:test";
import assert from "node:assert/strict";
import { langFrom, pushText, firstOf } from "../server/src/lib/pushText.ts";
import { friendAlert } from "../server/src/lib/push.ts";
import { outingAlert } from "../server/src/lib/outings.ts";
import { joinedAlert } from "../server/src/lib/growthDays.ts";

test("language from Accept-Language", () => {
  assert.equal(langFrom("pl-PL,pl;q=0.9,en;q=0.8"), "pl");
  assert.equal(langFrom("pt-PT"), "pt-PT");
  assert.equal(langFrom("pt-BR,en"), "pt-BR");
  assert.equal(langFrom("pt"), "pt-BR");
  assert.equal(langFrom("es-MX"), "es");
  assert.equal(langFrom("fr-FR,de"), "en");
  assert.equal(langFrom(undefined), "en");
});

test("English pushes read exactly as before", () => {
  for (const ev of ["request", "yes", "added"] as const) {
    const t = ev === "request" ? pushText.friendRequest : ev === "yes" ? pushText.friendYes : pushText.friendAdded;
    assert.deepEqual(t("Maya", "en"), friendAlert(ev, "Maya Tan"));
  }
  assert.deepEqual(pushText.outing("Priya", "Bar Cicheti", "en"), outingAlert("Priya Sharma", "Bar Cicheti"));
  assert.deepEqual(pushText.joined("Sam Lee", "en"), joinedAlert("Sam Lee"));
  assert.deepEqual(pushText.joined(" ", "en"), joinedAlert(" "));
});

test("other languages fill names in", () => {
  assert.equal(pushText.friendRequest(firstOf("Ana Souza", "pt-BR"), "pt-BR").title, "Ana quer ser seu amigo no Chili");
  assert.equal(pushText.listAdded("Ola", "Atlas", 2, "Randki", "pl").title, "Ola dodał(a) Atlas i 2 więcej");
  assert.equal(firstOf("", "es"), "Alguien");
});
