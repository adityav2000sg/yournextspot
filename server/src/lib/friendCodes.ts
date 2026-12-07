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
 * instead of 90, so guessing someone's code is impractical. Five or six digits if those are taken.
 * Older two- and three-digit codes keep working: lookups match the stored code whatever its length.
 * At most 11 characters in all: the app's share card only prints codes that short.
 */
export const MAX_CODE_LENGTH = 11;

export function friendCodeFor(name: string | null | undefined, attempt: number) {
  const digits = attempt < 10 ? 4 : attempt < 16 ? 5 : 6;
  const n = crypto.randomInt(10 ** (digits - 1), 10 ** digits);
  return `${codeStem(name).slice(0, MAX_CODE_LENGTH - digits)}${n}`;
}
