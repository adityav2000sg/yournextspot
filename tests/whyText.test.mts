import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import type { AddressInfo } from "node:net";
import test from "node:test";
import express from "express";
import { buzzLine } from "../server/src/lib/buzz.ts";
import type { Lang } from "../server/src/lib/pushText.ts";
import { crowdLine } from "../server/src/lib/recsEngine.ts";
import { REFUSALS, refusalIn, refusalsInTheirLanguage } from "../server/src/lib/refusalText.ts";
import { pickTogether, type TogetherPerson } from "../server/src/lib/together.ts";
import { picksIn, reasonIn, vouchIn } from "../server/src/lib/whyText.ts";

const others: Lang[] = ["es", "pt-BR", "pt-PT", "pl"];

const bz = (sources: number, signature: string) => buzzLine({ top: { source: "Eatbook", publishedAt: new Date() }, sources, signature } as never);
const VOTES = [
  "Maya loved it", "A friend loved it", "Maya and 1 more friend loved it", "A friend and 2 more friends loved it", "Loved by 12 people on Chili",
  "An old favourite. Worth a return trip", "People with your taste loved it", "Food creators are posting about it on Instagram",
  crowdLine(4.7, 12300)!, bz(1, ""), bz(3, "Chilli crab"), "No. 4 on Asia's 50 Best Bars 2026",
];

test("every vote behind a pick is said in every language, and English is untouched", () => {
  for (const v of VOTES) {
    assert.equal(vouchIn(v, "en"), v);
    for (const l of others) {
      const t = vouchIn(v, l);
      assert.notEqual(t, v, `${l}: ${v}`);
      assert.ok(!/undefined|loved|people|wrote| more |A friend/.test(t), `${l}: ${t}`);
    }
  }
  assert.equal(vouchIn("Maya loved it", "pt-PT"), "Maya adorou");
  assert.equal(vouchIn("A friend loved it", "pt-BR"), "Alguém amou");
  assert.equal(vouchIn(bz(3, "Chilli crab"), "es"), "Reseña en Eatbook y en 2 más, esta semana. Hay que pedir: chilli crab");
});

test("a pick's reason follows its vote, and what an AI wrote is never touched", () => {
  const picks = [
    { key: "a", reason: "Maya loved it", vouch: { kind: "friend", line: "Maya loved it" } },
    { key: "b", reason: "Because you loved Burnt Ends: same smoky, date night feel" },
    { key: "c", reason: "Because you loved Burnt Ends, and this grill is smokier" },
    { key: "d", reason: "On the river, with the best light in town" },
  ];
  assert.equal(picksIn(picks, "en"), picks);
  const pl = picksIn(picks, "pl", new Set(["c"]));
  assert.deepEqual(pl[0], { key: "a", reason: "Maya poleca to miejsce", vouch: { kind: "friend", line: "Maya poleca to miejsce" } });
  assert.equal(pl[1].reason, "Bo lubisz to miejsce: Burnt Ends");
  assert.deepEqual(pl.slice(2), picks.slice(2));
  assert.equal(reasonIn("Well regarded, and new to you", "es"), "Con buena fama, y nuevo para ti");
});

test("where should we go: why it suits the group, in each language", () => {
  const at = (name: string) => ({ key: name, name, experience: "bar", cuisine: null, area: null, city: "Singapore", country: "SG", lat: 1.3, lng: 103.8 }) as never;
  const been = (name: string, verdict: number) => ({ place: at(name), verdict, visitDate: new Date("2026-03-01") });
  const people: TogetherPerson[] = [
    { id: "me", name: "Zed", visits: [been("Atlas", 5)], saves: [at("Nutmeg")] },
    { id: "p", name: "Priya Shah", visits: [been("Jigger", 4)], saves: [at("Atlas"), at("Nutmeg")] },
    { id: "a", name: "Arjun", visits: [], saves: [] },
  ];
  const why = (lang?: Lang) => Object.fromEntries(pickTogether(people, "me", { lang }).map((p) => [p.place.name, p.why]));
  assert.deepEqual(why(), { Nutmeg: "Priya and you want to try it. None of you have been.", Atlas: "Priya wants to try it. You're obsessed with it.", Jigger: "Priya would go back." });
  assert.deepEqual(why("en"), why());
  assert.deepEqual(why("es"), { Nutmeg: "Con ganas de ir: Priya y tú. Nadie del grupo ha ido todavía.", Atlas: "Con ganas de ir: Priya. Es una de tus obsesiones.", Jigger: "Volvería: Priya." });
  assert.equal(why("pl").Atlas, "Na liście życzeń: Priya. To jedna z twoich obsesji.");
  // The language never changes what's picked, or the order.
  for (const l of others) assert.deepEqual(Object.keys(why(l)), Object.keys(why()));
});

test("refusals: each is one the server still says, and none is one an app reads", () => {
  const src = new URL("../server/src/", import.meta.url);
  const code = ["routes/", "lib/"].flatMap((d) => readdirSync(new URL(d, src)).filter((f) => f.endsWith(".ts") && f !== "refusalText.ts").map((f) => readFileSync(new URL(d + f, src), "utf8"))).join("\n");
  for (const [en, say] of Object.entries(REFUSALS)) {
    assert.ok(code.includes(`"${en}"`), `no longer said: ${en}`);
    assert.ok(!/taken|switched on|signed in|finished|wrong|editor|admin|forbidden|signed out|account not found/i.test(en), `an app reads this one: ${en}`);
    assert.equal(refusalIn(en, "en"), en);
    for (const l of others) assert.ok(say[l] && say[l] !== en, `${l}: ${en}`);
  }
  assert.equal(refusalIn("You're in 20 crews already. Leave one first.", "es"), "Ya estás en 20 pandillas. Sal de una primero.");
  assert.equal(refusalIn("That username is taken. Try another.", "pl"), "That username is taken. Try another.");
});

test("only the error of a refusal changes on the way out", async (t) => {
  const app = express();
  app.use(refusalsInTheirLanguage);
  const error = "Voting is closed.";
  app.get("/no", (_q, r) => { r.status(409).json({ error, code: "x" }); });
  app.get("/ok", (_q, r) => { r.json({ error, list: [1] }); });
  app.get("/rows", (_q, r) => { r.json([1, 2]); });
  const s = app.listen(0);
  t.after(() => s.close());
  const get = async (path: string, lang: string) => {
    const r = await fetch(`http://127.0.0.1:${(s.address() as AddressInfo).port}${path}`, { headers: { "accept-language": lang } });
    return [r.status, await r.json()];
  };
  assert.deepEqual(await get("/no", "pl-PL"), [409, { error: "Głosowanie jest zamknięte.", code: "x" }]);
  assert.deepEqual(await get("/no", "en-GB"), [409, { error, code: "x" }]);
  assert.deepEqual(await get("/no", "fr"), [409, { error, code: "x" }]);
  assert.deepEqual(await get("/ok", "pl"), [200, { error, list: [1] }]);
  assert.deepEqual(await get("/rows", "pl"), [200, [1, 2]]);
});
