import crypto from "node:crypto";
import { isObjectionable } from "./wordFilter.js";

/**
 * @usernames for people search: 3 to 20 of a-z, 0-9, _ and . (stored lowercase, so "Maya" and "maya" are the same
 * name). No dot or underscore at either end, no two dots in a row, not all digits, nothing that reads as Chili or
 * staff, and nothing the word filter blocks.
 */
const RESERVED = new Set([
  "chili", "chilli", "chiliapp", "yournextspot", "admin", "administrator", "support", "help", "team", "staff", "official",
  "moderator", "mod", "root", "system", "apple", "appstore", "google", "press", "security", "privacy", "legal", "about",
  "settings", "me", "you", "everyone", "anonymous", "null", "undefined", "founder", "ceo", "beli",
]);

export const cleanUsername = (raw: string) => raw.trim().replace(/^@/, "").toLowerCase();

/** Why this can't be a username, or null when it can. */
export function usernameProblem(raw: string): string | null {
  const u = cleanUsername(raw);
  if (u.length < 3 || u.length > 20) return "Usernames are 3 to 20 characters.";
  if (!/^[a-z0-9._]+$/.test(u)) return "Use letters, numbers, dots and underscores only.";
  if (/^[._]|[._]$/.test(u) || u.includes("..")) return "Dots and underscores go in the middle, one at a time.";
  if (/^\d+$/.test(u)) return "Add a letter or two.";
  const bare = u.replace(/[._\d]/g, "");
  if (RESERVED.has(u) || RESERVED.has(bare) || /^(chili|chilli|yournextspot)/.test(bare) || /(official|support|admin)$/.test(bare)) return "That username is taken. Try another.";
  if (isObjectionable(u.replace(/[._]/g, " ")) || isObjectionable(bare)) return "That username isn't allowed. Try another.";
  return null;
}

/**
 * Usernames to offer someone in setup, best first, from the name on their account. Empty when there's no name to work
 * from, or when the "name" is only the front of their email: that would show part of their address to everyone.
 */
export function usernameIdeas(name: string | null | undefined, email?: string | null): string[] {
  const raw = (name ?? "").trim();
  if (!raw || raw.includes("@")) return [];
  const local = (email ?? "").split("@")[0].toLowerCase();
  if (local && raw.toLowerCase() === local) return [];
  const words = raw.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().split(/[\s-]+/).map((w) => w.replace(/[^a-z0-9]/g, "")).filter(Boolean);
  const first = words[0] ?? "", last = words.length > 1 ? words[words.length - 1] : "";
  const base = (first + last).slice(0, 17);
  if (!base) return [];
  const ideas = [
    first + last, ...(last ? [`${first}.${last}`, first + last[0], first[0] + last] : []), `${first}eats`,
    ...Array.from({ length: 6 }, () => `${base}${crypto.randomInt(10, 100)}`), `${base}${crypto.randomInt(100, 1000)}`,
  ];
  return [...new Set(ideas)].filter((u) => usernameProblem(u) === null);
}
