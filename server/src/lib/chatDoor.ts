import type { Request } from "express";
import type { AuthPayload } from "./auth.js";
import { env } from "../env.js";
import { prisma } from "../prisma.js";

/**
 * Where chats are closed (env.chatsClosedIn), and how Chili knows. Two things the app says with every request: the country
 * of the phone's App Store account, and the phone's time zone, for somebody who is only visiting. Boss, 30 Dec 2026: no
 * chats in the UK for now, everywhere else yes.
 */
const CLOCKS: Record<string, string[]> = { GBR: ["Europe/London", "Europe/Jersey", "Europe/Guernsey", "Europe/Isle_of_Man", "Europe/Belfast", "GB", "GB-Eire"] };

const shut = () => env.chatsClosedIn.filter((c) => c !== "NONE");
export const closedCountry = (c: string) => shut().includes(c.toUpperCase());
export const closedClock = (zone: string | null | undefined) => !!zone && shut().some((c) => CLOCKS[c]?.includes(zone));

const said = (req: Request, h: string) => String(req.get(h) ?? "").trim();

/** Switched off for everyone on the switches page. On never opens them where they're closed: that is `chatsClosed`. */
export const chatsOff = () => !env.appSwitches.chats;

/** Chats are closed to whoever is asking. Not said which country: closed too, unless their app got the list from an open one. */
export async function chatsClosed(req: Request): Promise<boolean> {
  if (!shut().length) return false;
  const country = said(req, "x-store-country"), zone = said(req, "x-time-zone");
  if (country && closedCountry(country)) return true;
  if (closedClock(zone)) return true;
  if (country && zone) return false;
  // The share card, and apps from before the time zone was sent.
  const u = await prisma.user.findUnique({ where: { id: (req as Request & { auth: AuthPayload }).auth.userId }, select: { chatsAt: true, timeZone: true } });
  return (!zone && closedClock(u?.timeZone)) || (!country && !u?.chatsAt);
}

/** Crew links bring together people who don't know each other, so they're closed where chats are. An app that hasn't heard its country yet may use them: it gets no chat. */
export async function crewLinksClosed(req: Request): Promise<boolean> {
  if (!shut().length) return false;
  const country = said(req, "x-store-country"), zone = said(req, "x-time-zone");
  if ((country && closedCountry(country)) || closedClock(zone)) return true;
  if (zone) return false;
  const u = await prisma.user.findUnique({ where: { id: (req as Request & { auth: AuthPayload }).auth.userId }, select: { timeZone: true } });
  return closedClock(u?.timeZone);
}

export const LINKS_CLOSED = { error: "Crew links aren't open in your country yet. A friend can add you to their crew instead." };
