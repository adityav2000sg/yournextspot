/**
 * Exchange rates for the Money total ("S$4,820 across 6 currencies"): one free daily table, fetched at most every
 * 12 hours and kept in memory. Source: ExchangeRate-API's open endpoint (no key, ~160 currencies incl. AED, VND, TWD),
 * which asks for a credit line wherever the rates show. If it's down, the last good table keeps serving; with none
 * at all the app shows each currency on its own, as before.
 */
const SOURCE = "https://open.er-api.com/v6/latest/USD";
const EVERY_MS = 12 * 3_600_000;

export type FxTable = { base: "USD"; rates: Record<string, number>; updatedAt: string; credit: string; creditUrl: string };
let table: FxTable | null = null;
let checkedAt = 0;
let inFlight: Promise<void> | null = null;

/** Only sane rows: three-letter codes and positive finite numbers. */
export function cleanRates(raw: unknown): Record<string, number> {
  const out: Record<string, number> = {};
  if (!raw || typeof raw !== "object") return out;
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (/^[A-Z]{3}$/.test(k) && typeof v === "number" && Number.isFinite(v) && v > 0) out[k] = v;
  }
  return out;
}

/** `amount` in `from` as `to`, or null when either rate is missing. Rates are per 1 USD. */
export function convert(rates: Record<string, number>, amount: number, from: string, to: string): number | null {
  const a = rates[from.toUpperCase()], b = rates[to.toUpperCase()];
  if (!a || !b) return null;
  return (amount / a) * b;
}

async function refresh() {
  try {
    const r = await fetch(SOURCE, { signal: AbortSignal.timeout(6000) });
    if (!r.ok) return;
    const j = (await r.json()) as { result?: string; rates?: unknown; time_last_update_unix?: number };
    const rates = cleanRates(j.rates);
    if (j.result === "success" && rates.USD && Object.keys(rates).length > 50) {
      table = {
        base: "USD",
        rates,
        updatedAt: new Date((j.time_last_update_unix ?? Date.now() / 1000) * 1000).toISOString(),
        credit: "Rates by Exchange Rate API",
        creditUrl: "https://www.exchangerate-api.com",
      };
    }
  } catch {
    // Keep the last good table.
  } finally {
    checkedAt = Date.now();
  }
}

/** The current table. The first call waits for the lookup; after that a stale table keeps serving while it refreshes.
 *  With no table, a failed lookup is retried at most every 10 minutes. */
export async function fxTable(): Promise<FxTable | null> {
  const stale = Date.now() - checkedAt >= (table ? EVERY_MS : 600_000);
  if (stale && !inFlight) inFlight = refresh().finally(() => { inFlight = null; });
  if (inFlight && !table) await inFlight;
  return table;
}
