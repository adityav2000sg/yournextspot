import { createHash } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { reserve, settle, worstCost } from "../lib/askChili.js";
import { TRIP_JSON_SCHEMA, TRIP_SYSTEM, tripModel, type TripSaid } from "../lib/askTrip.js";

/** A Thursday. */
const TODAY = "2026-12-31";
/** Made-up sentences, and each one's answer as "Delhi/2027-01-02/2027-01-14 Mumbai/..": first day-last day of the trip after "|". */
export const TRIPS: [sentence: string, want: string][] = [
  ["Going to Dheli from 2nd to 14 then going to Bombay till the 18th", "Delhi/2027-01-02/2027-01-14 Mumbai/2027-01-14/2027-01-18 | 2027-01-02..2027-01-18"],
  ["im goin to deli 2nd to 14 an then bombay till 18", "Delhi/2027-01-02/2027-01-14 Mumbai/2027-01-14/2027-01-18 | 2027-01-02..2027-01-18"],
  ["3 nights in Rome then 2 in Florance from the 5th of march", "Rome/2027-03-05/2027-03-08 Florence/2027-03-08/2027-03-10 | 2027-03-05..2027-03-10"],
  ["flying from Dubai to Lisbn next week", "Lisbon// | 2027-01-04..2027-01-10"],
  ["Tokio for 5 days", "Tokyo// | .."],
  ["make me a food trip to italy", "// | .."],
  ["Me voy a Barselona del 5 al 9 y luego a Madrid hasta el 12", "Barcelona/2027-01-05/2027-01-09 Madrid/2027-01-09/2027-01-12 | 2027-01-05..2027-01-12"],
  ["we land in bankok on friday and leave on tuesday", "Bangkok// | 2027-01-01..2027-01-05"],
  ["Paris in febuary", "Paris// | .."],
  ["I need a holiday", " | .."],
  ["10 to 14 Feb in Milan, back in London on the 15th", "Milan// | 2027-02-10..2027-02-14"],
  ["Wyjazd do Rzymu od piątku do niedzieli", "Rome// | 2027-01-01..2027-01-03"],
];
/** One stop's own days may be left out or be the trip's: both lead to the same trip. */
export function tripRight(want: string, t: TripSaid | null): boolean {
  if (!t) return false;
  const [stops, span] = want.split("|").map((s) => s.trim()), list = stops ? stops.split(" ") : [];
  if (`${t.from}..${t.to}` !== span || t.stops.length !== list.length) return false;
  return list.every((w, i) => {
    const [city, from, to] = w.split("/"), s = t.stops[i];
    return s.city === city && (list.length === 1 || (s.from === from && s.to === to) || (!!s.nights && s.nights === (Date.parse(to) - Date.parse(from)) / 86_400_000));
  });
}

const version = createHash("sha256").update(JSON.stringify([env.askAiModel, TRIP_SYSTEM, TRIP_JSON_SCHEMA, TRIPS])).digest("hex").slice(0, 12);
const now = { state: env.askAiKey ? "not run" : "no key", asked: 0, understood: 0, halfWithinMs: 0, misses: [] as string[] };
export const tripCheck = () => now;

/** Once for each wording or model, where the key lives. About half a cent, out of Ask's monthly limit. Nothing here comes from a person. */
export async function runTripCheck(client = env.askAiKey ? new Anthropic({ apiKey: env.askAiKey, maxRetries: 2, timeout: 20_000 }) : null) {
  if (!client) return;
  const keep = (what: string, count: number) => prisma.aiUsage.createMany({ data: [{ day: version, kind: `trip-check-${what}`, count }], skipDuplicates: true });
  if (!(await keep("claimed", 1)).count) {
    const rows = await prisma.aiUsage.findMany({ where: { day: version } }), read = (k: string) => rows.find((r) => r.kind === `trip-check-${k}`)?.count ?? 0;
    if (read("asked")) Object.assign(now, { state: "done", asked: read("asked"), understood: read("understood") });
    return;
  }
  now.state = "running";
  const held = worstCost(Buffer.byteLength(TRIP_SYSTEM + JSON.stringify(TRIP_JSON_SCHEMA)) + 3_000), times: number[] = [];
  for (const [sentence, want] of TRIPS) {
    if (!(await reserve(held, env.askMonthlyUsd * 1_000_000))) break;
    const t = Date.now();
    try {
      const a = await tripModel(client, sentence, TODAY);
      await settle(held, a.microUsd);
      if (tripRight(want, a.trip)) now.understood++; else now.misses.push(`${sentence} | ${JSON.stringify(a.trip)}`);
    } catch (e) {
      if (e instanceof Anthropic.APIError && e.status) await settle(held, 0).catch(() => {});
      now.misses.push(`${sentence} | error`);
    }
    times.push(Date.now() - t); now.asked++;
  }
  times.sort((a, b) => a - b);
  Object.assign(now, { state: "done", halfWithinMs: times[times.length >> 1] ?? 0 });
  await keep("asked", now.asked); await keep("understood", now.understood);
}
