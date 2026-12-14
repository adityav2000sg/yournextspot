/**
 * Reading the answer to "what are food creators on Instagram recommending around here": one venue per line,
 * "Name | why", sometimes numbered, bulleted or in bold. Anything that isn't a plausible venue name is dropped.
 */
export type InstaPlace = { name: string; why: string };

export function instaLines(text: string, max = 12): InstaPlace[] {
  const out: InstaPlace[] = [];
  const seen = new Set<string>();
  for (const raw of text.split("\n")) {
    let line = raw.replace(/\*\*|__|`/g, "").replace(/^\s*(?:[-*•]|\d{1,2}[.)])\s*/, "").trim();
    if (!line) continue;
    const [namePart, ...rest] = line.split(/\s*\|\s*|\s+[–—]\s+|:\s+/);
    const name = namePart.replace(/\s*\(.*?\)\s*/g, " ").replace(/[.;,]+$/, "").replace(/\s+/g, " ").trim();
    line = rest.join(" ").trim();
    if (name.length < 2 || name.length > 60 || name.split(" ").length > 7 || !/[a-z]/i.test(name)) continue;
    if (/^(here|sure|these|note|sources?|venue|name)\b/i.test(name)) continue;
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({ name, why: line.replace(/[.]+$/, "").slice(0, 80) });
    if (out.length >= max) break;
  }
  return out;
}
