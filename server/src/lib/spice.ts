/**
 * Your spice level: how far into the city's food you've got, by distinct spots logged (an outlet counts once).
 * Shown on the Chili card, where it sets how hot the art burns, and in the app. Levels never go down.
 * Pure, so tests can import it directly.
 */

export type SpiceLevel = {
  index: number;        // 0 Mild … 4 Reaper
  key: string;
  name: string;
  line: string;
  heat: number;         // how hot the card art burns, 0–1+
  spots: number;
  next: string | null;  // the next level's name
  toNext: number;       // spots still to go (0 at the top)
};

export const LEVELS = [
  { key: "mild", name: "Mild", min: 0, heat: 0.46, line: "Just warming up." },
  { key: "medium", name: "Medium", min: 10, heat: 0.56, line: "Starting to feel it." },
  { key: "hot", name: "Hot", min: 25, heat: 0.66, line: "Properly on fire now." },
  { key: "extra-hot", name: "Extra Hot", min: 50, heat: 0.77, line: "Most people tap out before here." },
  { key: "reaper", name: "Reaper", min: 100, heat: 0.89, line: "A hundred spots. Nothing scares you." },
] as const;

export function spiceLevel(spots: number): SpiceLevel {
  const n = Math.max(0, Math.floor(spots));
  let i = 0;
  while (i + 1 < LEVELS.length && n >= LEVELS[i + 1].min) i++;
  const l = LEVELS[i], nx = LEVELS[i + 1];
  return {
    index: i, key: l.key, name: l.name, line: l.line, heat: l.heat, spots: n,
    next: nx ? nx.name : null,
    toNext: nx ? nx.min - n : 0,
  };
}

/** "4 more spots to Hot", or the top-level line. */
export function nextLine(s: SpiceLevel): string {
  if (!s.next) return s.line;
  return `${s.toNext} more ${s.toNext === 1 ? "spot" : "spots"} to ${s.next}.`;
}
