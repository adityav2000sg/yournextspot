/**
 * S3: Apple asks apps with user content to filter objectionable material (App Review Guideline 1.2), not only to let
 * people report it. Comments and shared list names go through this before they're saved. It catches slurs and the
 * strongest abuse, including l33t spellings, spacing and repeated letters; mild swearing ("this place is damn good")
 * is fine for a food app and isn't blocked. Reports and blocks still handle the rest.
 */
// Kept as base64 so the words don't sit in plain text in the repo; decoded once at startup.
const ENCODED = [
  "bmlnZ2Vy", "bmlnZ2E=", "ZmFnZ290", "ZmFn", "cmV0YXJk", "Y2hpbms=", "c3BpYw==", "a2lrZQ==", "d2V0YmFjaw==", "dHJhbm55",
  "ZHlrZQ==", "Y29vbg==", "Z29vaw==", "cGFraQ==", "cmFnaGVhZA==", "dG93ZWxoZWFk", "Y3VudA==", "d2hvcmU=", "c2x1dA==",
  "a2lsbCB5b3Vyc2VsZg==", "a3lz", "cmFwZQ==", "bW90aGVyZnVja2Vy", "ZnVjayB5b3U=", "c3RmdQ==",
];
const WORDS = ENCODED.map((w) => Buffer.from(w, "base64").toString("utf8"));

const LEET: Record<string, string> = { "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s", "!": "i", "|": "i" };

/** Lower case, l33t undone, accents dropped, repeated letters squeezed ("fuuuck" -> "fuck"). */
export function normalise(text: string): string {
  return text
    .toLowerCase()
    .normalize("NFKD").replace(/[̀-ͯ]/g, "")
    .replace(/[013457@$!|]/g, (c) => LEET[c] ?? c)
    .replace(/(.)\1{2,}/g, "$1$1");
}

/** True when the text contains a blocked word or phrase as whole words, also spelled out ("n i g g e r", "f.a.g"). */
export function isObjectionable(text: string): boolean {
  // Stretched letters are tried both ways: "cuuuunt" as "cuunt" and as "cunt".
  return hits(normalise(text)) || hits(normalise(text).replace(/(.)\1+/g, "$1"));
}

function hits(norm: string): boolean {
  const tokens = norm.replace(/[^a-z]+/g, " ").trim().split(" ").filter(Boolean);
  // Runs of single letters are glued back together, so spaced-out spellings read as the word they spell.
  const glued: string[] = [];
  for (let i = 0; i < tokens.length; ) {
    if (tokens[i].length === 1) {
      let j = i;
      let w = "";
      while (j < tokens.length && tokens[j].length === 1) w += tokens[j++];
      glued.push(w);
      i = j;
    } else glued.push(tokens[i++]);
  }
  const line = ` ${glued.join(" ")} `;
  return WORDS.some((w) => new RegExp(` ${w}(s|es|ed|ing)? `).test(line));
}

export const BLOCKED = { error: "That has words Chili doesn't allow. Try saying it another way." };
