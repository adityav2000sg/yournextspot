/**
 * In-memory sliding-window limits: at most `limit` hits per key in any `windowMs`. Chili runs as one server, so
 * memory is enough; a restart forgets the counts, which errs on the friendly side. Self-contained for tests.
 */
export type Limiter = {
  /** Counts a hit and says yes, or says no (without counting) when the key is at its limit. */
  take(key: string, now?: number): boolean;
  /** Whether the key has room for another hit, without counting one. */
  allowed(key: string, now?: number): boolean;
  /** Counts a hit without asking (for example a wrong guess). */
  hit(key: string, now?: number): void;
  reset(): void;
};

export function slidingWindow(limit: number, windowMs: number): Limiter {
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
  };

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
