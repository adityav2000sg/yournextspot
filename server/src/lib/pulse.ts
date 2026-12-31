import { env } from "../env.js";

/**
 * How long an open app waits before asking /pulse again. Quick just after something changed or Chili was opened, slower
 * the longer nothing does: 6 seconds for the first minute, then 10, 20 and 30. The app does as `every` says, so
 * PULSE_EVERY in Railway (6 when it isn't set, up to 120) slows every phone within a minute or two, without a new build.
 */
const STEPS: [quietFor: number, every: number][] = [[600_000, 30], [180_000, 20], [60_000, 10], [0, 6]];
const MAX = 120, KEEP = 20_000;
/** Longer away than the wait we asked for and a bit: Chili was closed, and opening it starts quick again. */
const AWAY = 45_000;

const seen = new Map<string, { stamp: string; since: number; at: number; every: number }>();

export function nextPulse(id: string, stamp: string, now = Date.now(), base = env.pulseEvery): number {
  const p = seen.get(id);
  const since = p && p.stamp === stamp && now - p.at < p.every * 1000 + AWAY ? p.since : now;
  const step = STEPS.find(([quiet]) => now - since >= quiet)![1];
  const every = Math.min(MAX, Math.round((step * base) / 6));
  if (seen.size >= KEEP && !p) seen.clear();
  seen.set(id, { stamp, since, at: now, every });
  return every;
}
