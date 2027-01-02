import assert from "node:assert/strict";
import test from "node:test";
import { askUserText, cleanFilters, costOf, reserve, settle, spentThisMonth, understand, withoutChat, worstCost, type AskFilters } from "../server/src/lib/askChili.ts";
import { choosable, cleanChoice, isQuick, pickUserText } from "../server/src/lib/askPick.ts";
import { prisma } from "../server/src/prisma.ts";
import { grade } from "../server/src/askCheck/grade.ts";
import { CASES } from "../server/src/askCheck/questions.ts";

const base: AskFilters = { intent: "places", kind: "any", dishes: [], alsoCalled: [], cuisines: [], place: "", people: [], where: "", nearMe: false, from: "", to: "", month: 0, vibes: [], diets: [], party: 0, price: "any", verdict: "any", isNew: false, measure: "none", time: "", booking: "none", occasion: "", say: "" };

test("a place or a person nobody typed is dropped", () => {
  const f = cleanFilters({ ...base, place: "Ichiran", people: ["Sam", "Priya"] }, "ramen with sam in Tokyo")!;
  assert.equal(f.place, "");
  assert.deepEqual(f.people, ["Sam"]);
  assert.equal(cleanFilters({ ...base, intent: "order", place: "Amò" }, "what's good at Amo")!.place, "Amò");
  // A follow-up may keep the place from the question before.
  assert.equal(cleanFilters({ ...base, intent: "order", place: "Cicheti" }, "what should I order there?", { ...base, place: "Cicheti" })!.place, "Cicheti");
});

test("bad shapes and impossible dates don't get through", () => {
  assert.equal(cleanFilters({ intent: "places" }, "x"), null);
  assert.equal(cleanFilters("no", "x"), null);
  const f = cleanFilters({ ...base, intent: "memory", from: "2026-12-31", to: "2026-01-01", measure: "money" }, "x")!;
  assert.deepEqual([f.from, f.to, f.measure], ["", "", "none"]);
  const friday = cleanFilters({ ...base, intent: "book", from: "2027-01-01", to: "2026-12-29" }, "a table on Friday")!;
  assert.deepEqual([friday.from, friday.to], ["2027-01-01", "2027-01-01"], "the day they want is kept");
  assert.equal(cleanFilters({ ...base, from: "2026-02-31" }, "x")!.from, "");
});

test("every question is different, and each one's own answer would pass", () => {
  assert.ok(CASES.length >= 276);
  assert.equal(new Set(CASES.map((c) => c[0] + JSON.stringify(c[3] ?? ""))).size, CASES.length);
  for (const c of CASES) {
    const first = (v: unknown): unknown => (typeof v === "string" ? v.split("|").at(-1) : Array.isArray(v) ? v.map(first) : v);
    const right = { ...base, intent: first(c[1]), ...Object.fromEntries(Object.entries(c[2] ?? {}).map(([k, v]) => [k, first(v)])) };
    const cleaned = cleanFilters(right, c[0], c[3] ? { ...base, ...c[3] } : null);
    assert.deepEqual(grade(c, cleaned), [], c[0]);
  }
  assert.ok(grade(CASES[0], { ...base, intent: "vague" }).length >= 2);
});

test("the monthly stop holds, even when many ask at once", { skip: !process.env.DATABASE_URL }, async () => {
  const month = "1999-01", clear = () => prisma.aiUsage.deleteMany({ where: { day: month } });
  await clear();
  const cap = 5_000, each = 600;
  const got = await Promise.all(Array.from({ length: 30 }, () => reserve(each, cap, month)));
  assert.equal(got.filter(Boolean).length, 8);
  assert.ok((await spentThisMonth(month)) <= cap);
  await settle(each, 100.2, month);
  assert.equal(await spentThisMonth(month), 8 * each - each + 101);
  assert.equal(await reserve(each, cap, month), true);
  assert.equal(await reserve(1, 0, "1999-01"), false);
  await clear();
});

test("a normal question costs far less than is set aside, and no key means no answer", async () => {
  const real = costOf({ input_tokens: 1700, output_tokens: 200, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 });
  assert.ok(real < 300 && real < worstCost(8_000));
  if (!process.env.ASK_AI_KEY) assert.equal(await understand("ramen", "2026-12-29"), null);
});
test.after(() => prisma.$disconnect());

test("the check on our own questions runs once per version and stays inside the monthly limit", { skip: !process.env.DATABASE_URL }, async () => {
  const { askCheck, runAskCheck } = await import("../server/src/askCheck/index.ts");
  const { PICK_CASES } = await import("../server/src/askCheck/picks.ts");
  const asked = CASES.length + PICK_CASES.length;
  let calls = 0;
  const pretend = { messages: { create: async () => { calls++; return { stop_reason: "end_turn", usage: { input_tokens: 1000, output_tokens: 100 }, content: [{ type: "text", text: JSON.stringify(base) }] }; } } } as never;
  await prisma.aiUsage.deleteMany({ where: { day: askCheck().version } });
  const before = await spentThisMonth();
  await Promise.all([runAskCheck(pretend), runAskCheck(pretend)]);
  assert.equal(calls, asked);
  assert.equal(askCheck().asked, asked);
  assert.ok(askCheck().understood < asked && askCheck().misses.length === asked - askCheck().understood);
  assert.equal((await spentThisMonth()) - before, asked * 150);
  await prisma.aiUsage.deleteMany({ where: { day: askCheck().version } });
});

test("the model is given last month and last year ready worked out", () => {
  assert.match(askUserText("x", "2026-01-15"), /Last year is 2025-01-01 to 2025-12-31.*Last month is 2025-12-01 to 2025-12-31/);
  assert.match(askUserText("x", "2028-03-31"), /Last month is 2028-02-01 to 2028-02-29/);
});

test("talk is only for talk, an occasion isn't a mood, and a place just suggested can be meant", () => {
  assert.equal(cleanFilters({ ...base, intent: "chat", say: "Hello. What do you feel like?" }, "hi")!.say, "Hello. What do you feel like?");
  assert.equal(cleanFilters({ ...base, say: "Try Zuma" }, "dinner")!.say, "");
  assert.deepEqual(cleanFilters({ ...base, occasion: "birthday dinner", vibes: ["birthday", "quiet"] }, "quiet birthday dinner")!.vibes, ["quiet"]);
  assert.equal(cleanFilters({ ...base, intent: "count", occasion: "birthday" }, "x")!.occasion, "");
  assert.equal(cleanFilters({ ...base, intent: "opinion", place: "Orfali Bros" }, "is the second one good?", null, ["Row on 45", "Orfali Bros"])!.place, "Orfali Bros");
  assert.equal(cleanFilters({ ...base, intent: "opinion", place: "Nobu" }, "is the second one good?", null, ["Row on 45"])!.place, "");
  assert.equal(withoutChat({ ...base, intent: "chat" }).intent, "vague");
  const t = askUserText("Cheaper", "2026-12-31", { ...base, say: "never sent back" }, { said: ["New Years dinner"], shown: ["Zuma"] });
  assert.ok(t.includes("New Years dinner") && t.includes("Zuma") && !t.includes("never sent back"));
});

test("only numbers on the list are picks, and the line can't name a place it didn't pick", () => {
  const list = ["Zuma", "Orfali Bros", "Za Za Slice"].map((name) => ({ name, kind: "restaurant", known: "" }));
  assert.deepEqual(cleanChoice({ picks: [2, 9, 2, 0, 1.5, 1], say: " Both suit tonight. " }, list), { picks: [1, 0], say: "Both suit tonight." });
  assert.equal(cleanChoice({ picks: [1], say: "Orfali Bros is better." }, list)!.say, "");
  assert.equal(cleanChoice({ picks: [7], say: "x" }, list), null);
  assert.equal(cleanChoice({ picks: "1", say: "x" }, list), null);
  assert.ok(isQuick("Shawerma Alfarooj") && isQuick("Za Za Slice") && isQuick("X", "fast_food_restaurant") && !isQuick("Berenjak", "persian_restaurant"));
  const s = choosable({ name: "A", kind: "restaurant", place: null, votes: [{ kind: "friend", line: "Asha is obsessed with it" }], score: 1 });
  assert.ok(!JSON.stringify(s).includes("Asha"), "a friend is never named to the model");
  const text = pickUserText(["New Years dinner", "Cheaper"], "2026-12-31", "Dubai", { ...base, occasion: "New Year's Eve dinner", price: "cheap" }, ["Zuma"], list);
  assert.match(text, /Thursday 2026-12-31[\s\S]*turned down: \["Zuma"\][\s\S]*2\. Orfali Bros/);
});
