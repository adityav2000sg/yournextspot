import { createHash } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { ASK_SYSTEM, FILTERS_JSON_SCHEMA, askModel, filtersSchema, reserve, settle, worstCost, type AskFilters } from "../lib/askChili.js";
import { PICK_SYSTEM, pickModel, pickUserText } from "../lib/askPick.js";
import { grade, mustPass } from "./grade.js";
import { PICK_CASES, PICK_LIST, gradePick, listFor } from "./picks.js";
import { CASES, TODAY } from "./questions.js";

/**
 * Puts our own made-up questions to the model once for each new wording or model, right where the key lives,
 * and keeps the score. A couple of cents a run, out of the same monthly limit. Nothing here comes from a person.
 */
const EMPTY: AskFilters = { intent: "vague", kind: "any", dishes: [], alsoCalled: [], cuisines: [], place: "", people: [], where: "", nearMe: false, from: "", to: "", month: 0, vibes: [], diets: [], party: 0, price: "any", verdict: "any", isNew: false, measure: "none", time: "", booking: "none", occasion: "", say: "" };
const version = createHash("sha256").update(JSON.stringify([env.askAiModel, ASK_SYSTEM, FILTERS_JSON_SCHEMA, CASES, PICK_SYSTEM, PICK_LIST, PICK_CASES])).digest("hex").slice(0, 12);

export type AskCheck = { ready: boolean; model: string; version: string; state: "no key" | "not run" | "running" | "done" | "stopped"; asked: number; understood: number; allergyMissed: number; errors: number; cents: number; halfWithinMs: number; misses: string[]; /** What it said to a few whole conversations, to be read. Kept until the server starts again. */ picks: string[] };
const now: AskCheck = { ready: !!env.askAiKey, model: env.askAiModel, version, state: env.askAiKey ? "not run" : "no key", asked: 0, understood: 0, allergyMissed: 0, errors: 0, cents: 0, halfWithinMs: 0, misses: [], picks: [] };
export const askCheck = () => now;

const kind = (what: string) => `ask-check-${what}`;
const keep = (what: string, count: number) =>
  prisma.aiUsage.upsert({ where: { day_kind: { day: version, kind: kind(what) } }, update: { count }, create: { day: version, kind: kind(what), count } });

export async function runAskCheck(client = env.askAiKey ? new Anthropic({ apiKey: env.askAiKey, maxRetries: 2, timeout: 20_000 }) : null) {
  if (!client) return;
  // One server claims each version, so a restart or a second copy can't pay for the same run twice.
  const claimed = await prisma.aiUsage.createMany({ data: [{ day: version, kind: kind("claimed"), count: 1 }], skipDuplicates: true });
  if (!claimed.count) {
    const rows = await prisma.aiUsage.findMany({ where: { day: version } });
    const read = (what: string) => rows.find((r) => r.kind === kind(what))?.count ?? 0;
    if (read("asked")) Object.assign(now, { state: "done", asked: read("asked"), understood: read("understood"), allergyMissed: read("allergy"), errors: read("errors"), cents: read("microusd") / 10_000 });
    return;
  }
  now.state = "running";
  const held = worstCost(Buffer.byteLength(ASK_SYSTEM + JSON.stringify(FILTERS_JSON_SCHEMA)) + 3_000), queue = [...CASES], times: number[] = [];
  let micro = 0, stopped = false;
  await Promise.all(Array.from({ length: 5 }, async () => {
    for (let c = queue.shift(); c && !stopped; c = queue.shift()) {
      if (!(await reserve(held, env.askMonthlyUsd * 1_000_000))) { stopped = true; return; }
      const t = Date.now();
      let bad: string[];
      try {
        const a = await askModel(client, c[0], TODAY, c[3] ? filtersSchema.parse({ ...EMPTY, ...c[3] }) : null);
        micro += a.microUsd;
        await settle(held, a.microUsd);
        bad = grade(c, a.filters);
      } catch (e) {
        if (e instanceof Anthropic.APIError && e.status) await settle(held, 0).catch(() => {});
        now.errors++;
        bad = [`error: ${e instanceof Anthropic.APIError ? `${e.status ?? "no answer"} ${e.name}` : (e as Error).name}`];
        if (now.errors > 8) stopped = true;
      }
      times.push(Date.now() - t);
      now.asked++;
      if (!bad.length) now.understood++;
      else { if (mustPass(c)) now.allergyMissed++; now.misses.push(`${c[0]} | ${bad.join("; ")}`); }
    }
  }));
  for (const c of PICK_CASES) {
    if (stopped) break;
    if (!(await reserve(held, env.askMonthlyUsd * 1_000_000))) { stopped = true; break; }
    const list = listFor(c);
    let bad: string[], told = "";
    try {
      const a = await pickModel(client, pickUserText(c.said, "2026-12-31", "Dubai", filtersSchema.parse({ ...EMPTY, intent: "places", ...c.filters }), c.not ?? [], list), list);
      micro += a.microUsd;
      await settle(held, a.microUsd);
      bad = gradePick(c, a.out);
      told = a.out ? `${a.out.say} [${a.out.picks.map((i) => list[i].name).join(", ")}]` : "no answer";
    } catch (e) {
      if (e instanceof Anthropic.APIError && e.status) await settle(held, 0).catch(() => {});
      now.errors++;
      bad = [`error: ${(e as Error).name}`];
    }
    now.asked++;
    now.picks.push(`${c.said.at(-1)} | ${told}`);
    if (bad.length) now.misses.push(`picks: ${c.said.at(-1)} | ${bad.join("; ")}`); else now.understood++;
  }
  times.sort((a, b) => a - b);
  Object.assign(now, { state: stopped ? "stopped" : "done", cents: micro / 10_000, halfWithinMs: times[times.length >> 1] ?? 0 });
  await Promise.all([keep("asked", now.asked), keep("understood", now.understood), keep("allergy", now.allergyMissed), keep("errors", now.errors), keep("microusd", Math.round(micro))]);
  console.log(`ask check: ${now.understood} of ${now.asked}, ${now.allergyMissed} allergy questions missed`);
}
