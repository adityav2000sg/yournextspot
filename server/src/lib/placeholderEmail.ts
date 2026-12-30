/**
 * Someone who signed in without giving an email still needs a unique one in the database. ".invalid" can never be
 * registered (RFC 2606), so no stranger can own it, get mail meant for them, or ask for a sign-in code to it.
 */
const PLACEHOLDER = "@users.chili.invalid";
export const placeholderEmail = (name: string) => `${name}${PLACEHOLDER}`.toLowerCase();
export const isRealEmail = (email: string) => !email.toLowerCase().endsWith(".invalid");
