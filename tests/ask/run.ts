/**
 * Puts the 200 questions to a model and says how many it understood and what it cost. Costs real money (cents).
 *   ASK_AI_KEY=... npx tsx tests/ask/run.ts                                         Claude, model from ASK_AI_MODEL
 *   OTHER_URL=https://api.example.com/v1 OTHER_KEY=... OTHER_MODEL=... OTHER_PRICE=0.1,0.5 npx tsx tests/ask/run.ts
 * To use a model: 95% or more understood, and every allergy question caught.
 */
import Anthropic from "@anthropic-ai/sdk";
import { ASK_SYSTEM, FILTERS_JSON_SCHEMA, askModel, askUserText, cleanFilters, filtersSchema, type AskFilters } from "../../server/src/lib/askChili.ts";
import { env } from "../../server/src/env.ts";
import { grade, mustPass } from "../../server/src/askCheck/grade.ts";
import { CASES, TODAY } from "../../server/src/askCheck/questions.ts";

const EMPTY: AskFilters = { intent: "vague", kind: "any", dishes: [], alsoCalled: [], cuisines: [], place: "", people: [], where: "", nearMe: false, from: "", to: "", month: 0, vibes: [], diets: [], party: 0, price: "any", verdict: "any", isNew: false, measure: "none", time: "", booking: "none", occasion: "", say: "" };
const { OTHER_URL, OTHER_KEY, OTHER_MODEL, OTHER_PRICE = "0,0" } = process.env;
const claude = new Anthropic({ apiKey: env.askAiKey || "none", timeout: 30_000 });

async function other(question: string, previous: AskFilters | null) {
  const r = await fetch(`${OTHER_URL}/chat/completions`, {
    method: "POST", headers: { "Content-Type": "application/json", Authorization: `Bearer ${OTHER_KEY}` }, signal: AbortSignal.timeout(30_000),
    body: JSON.stringify({ model: OTHER_MODEL, messages: [{ role: "system", content: ASK_SYSTEM }, { role: "user", content: askUserText(question, TODAY, previous) }],
      response_format: { type: "json_schema", json_schema: { name: "filters", strict: true, schema: FILTERS_JSON_SCHEMA } } }),
  });
  if (!r.ok) throw new Error(`${r.status} ${(await r.text()).slice(0, 200)}`);
  const d = (await r.json()) as { choices: { message: { content: string } }[]; usage: { prompt_tokens: number; completion_tokens: number } };
  const [i, o] = OTHER_PRICE.split(",").map(Number);
  let raw: unknown = null; try { raw = JSON.parse(d.choices[0].message.content); } catch { /* not JSON: counts as no answer */ }
  return { filters: cleanFilters(raw, question, previous), microUsd: d.usage.prompt_tokens * i + d.usage.completion_tokens * o };
}

let passed = 0, spent = 0, unsafe = 0, failed = 0; const times: number[] = [], lines: string[] = [];
const queue = [...CASES];
await Promise.all(Array.from({ length: 6 }, async () => {
  for (let c = queue.shift(); c; c = queue.shift()) {
    const previous = c[3] ? filtersSchema.parse({ ...EMPTY, ...c[3] }) : null, t = Date.now();
    let bad: string[];
    try {
      const a = OTHER_URL ? await other(c[0], previous) : await askModel(claude, c[0], TODAY, previous);
      spent += a.microUsd; bad = grade(c, a.filters);
    } catch (e) { failed++; bad = [`error: ${(e as Error).message.slice(0, 160)}`]; if (failed > 8) queue.length = 0; }
    times.push(Date.now() - t);
    if (!bad.length) passed++; else { if (mustPass(c)) unsafe++; lines.push(`✗ ${c[0]}\n    ${bad.join("\n    ")}`); }
  }
}));
times.sort((a, b) => a - b);
console.log(lines.join("\n"));
console.log(`\n${OTHER_MODEL ?? env.askAiModel}: ${passed} of ${CASES.length} understood (${(passed / CASES.length * 100).toFixed(1)}%), ${unsafe} allergy questions missed, ${failed} errors`);
console.log(`$${(spent / 1e6).toFixed(4)} for this run, half answered within ${times[times.length >> 1]} ms, slowest ${times.at(-1)} ms`);
process.exit(passed / CASES.length >= 0.95 && !unsafe && !failed ? 0 : 1);
