import crypto from "node:crypto";

/** The part of a name that makes a good code: the first name in plain capitals, if it looks like a name. */
export function codeStem(name: string | null | undefined) {
  const first = (name ?? "").trim().split(/\s+/)[0] ?? "";
  const plain = first.normalize("NFD").replace(/[̀-ͯ]/g, "").toUpperCase().replace(/[^A-Z]/g, "");
  // Relay emails turned into names ("x7h2kq9") aren't names.
  if (plain.length < 2 || /\d/.test(first)) return "CHILI";
  return plain.slice(0, 8);
}

/**
 * First name plus four random digits (ADITYA4821): still easy to say over a table, but 9,000 numbers per name
 * instead of 90, so guessing someone's code is impractical. A crowded name moves on to five then six digits after a few
 * clashes, and past those to random letters plus six digits (about 2,900 billion), so codes never run out.
 * Nobody picks their own: the digits are always ours.
 * Older two- and three-digit codes keep working: lookups match the stored code whatever its length.
 * At most 11 characters in all: the app's share card only prints codes that short.
 */
export const MAX_CODE_LENGTH = 11;

/** Tries to make before giving up: past the tenth they're random letters, so a clash there is next to impossible. */
export const CODE_TRIES = 16;
// No vowels, so random letters never spell anything.
const LETTERS = "BCDFGHJKLMNPQRSTVWXZ";

export function friendCodeFor(name: string | null | undefined, attempt: number) {
  if (attempt >= 10) {
    const letters = Array.from({ length: 5 }, () => LETTERS[crypto.randomInt(LETTERS.length)]).join("");
    return `${letters}${crypto.randomInt(100_000, 1_000_000)}`;
  }
  const digits = attempt < 3 ? 4 : attempt < 6 ? 5 : 6;
  const n = crypto.randomInt(10 ** (digits - 1), 10 ** digits);
  return `${codeStem(name).slice(0, MAX_CODE_LENGTH - digits)}${n}`;
}
