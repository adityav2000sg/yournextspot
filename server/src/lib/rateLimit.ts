/**
 * Sliding-window limits: at most `limit` hits per key in any `windowMs`. Counting happens in memory (Chili runs as one
 * server). A limiter given a `name` also reports each hit to an attached store (lib/rateStore.ts writes them to the
 * database), and the store replays recent hits at startup, so a deploy or restart no longer wipes the caps.
 * Without a store (tests, local runs) it is memory only. Self-contained for tests.
 */
export type HitStore = { record(name: string, key: string, at: number): void };
let store: HitStore | null = null;
const named = new Map<string, { windowMs: number; replay(key: string, at: number): void }>();

/** Every hit on a named limiter goes to `s` from now on. */
export function attachHitStore(s: HitStore | null) { store = s; }
/** Named limiters and their windows, so the store knows how far back to load. */
export function namedLimiters(): { name: string; windowMs: number }[] {
  return [...named.entries()].map(([name, l]) => ({ name, windowMs: l.windowMs }));
}
/** Puts a stored hit back into a named limiter (startup). Unknown names are ignored. */
export function replayHit(name: string, key: string, at: number) { named.get(name)?.replay(key, at); }

export type Limiter = {
  /** Counts a hit and says yes, or says no (without counting) when the key is at its limit. */
  take(key: string, now?: number): boolean;
  /** Whether the key has room for another hit, without counting one. */
  allowed(key: string, now?: number): boolean;
  /** Counts a hit without asking (for example a wrong guess). */
  hit(key: string, now?: number): void;
  reset(): void;
};

export function slidingWindow(limit: number, windowMs: number, name?: string): Limiter {
  const hits = new Map<string, number[]>();
  let swept = 0;

  const recent = (key: string, now: number) => {
    const all = hits.get(key);
    if (!all) return [];
    const keep = all.filter((t) => now - t < windowMs);
    if (keep.length) hits.set(key, keep);
    else hits.delete(key);
    return keep;
  };
  // Drop keys nobody has used for a whole window, at most once per window, so memory stays small.
  const sweep = (now: number) => {
    if (now - swept < windowMs) return;
    swept = now;
    for (const key of [...hits.keys()]) recent(key, now);
  };
  const add = (key: string, now: number) => {
    const list = recent(key, now);
    list.push(now);
    hits.set(key, list);
    if (name && store) store.record(name, key, now);
  };
  if (name) {
    named.set(name, {
      windowMs,
      replay(key, at) {
        if (Date.now() - at >= windowMs) return;
        const list = hits.get(key) ?? [];
        list.push(at);
        list.sort((a, b) => a - b);
        hits.set(key, list);
      },
    });
  }

  return {
    take(key, now = Date.now()) {
      sweep(now);
      if (recent(key, now).length >= limit) return false;
      add(key, now);
      return true;
    },
    allowed(key, now = Date.now()) {
      sweep(now);
      return recent(key, now).length < limit;
    },
    hit(key, now = Date.now()) {
      sweep(now);
      add(key, now);
    },
    reset() {
      hits.clear();
    },
  };
}

export const TOO_MANY = { error: "Too many tries. Try again later." };
