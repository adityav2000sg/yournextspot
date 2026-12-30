import { z } from "zod";
import { prisma } from "../prisma.js";

/**
 * An account is for people aged 16 and over (Boss, 30 Dec 2026).
 *
 * The app (1.3.6 and newer) sends `age` with a sign-in: whether they're 16 or over, and how we know. "said": the line by the
 * sign-in buttons. "apple": the age range on their Apple Account. The server keeps the yes, how, and the day; never an age,
 * a range or a birthday. Older apps and Android send nothing, and carry on as before.
 */
export const ageField = z.object({ over16: z.boolean(), how: z.enum(["said", "apple"]) }).optional().catch(undefined);
export type SaidAge = z.infer<typeof ageField>;

export const TOO_YOUNG = { error: "Accounts are for people aged 16 and over. What you log stays on this phone.", code: "too-young" };
/** Thrown where a new account would be made. Somebody who already has one is never stopped here. */
export class TooYoung extends Error {}

export function mayStart(age: SaidAge) {
  if (age?.over16 === false) throw new TooYoung();
}
/** For a new account. */
export const ageData = (age: SaidAge) => (age?.over16 ? { ageAt: new Date(), ageHow: age.how } : {});

/** Somebody already here says so as they sign in. Apple's answer is never replaced by their own word. */
export async function keepAge(userId: string, age: SaidAge) {
  if (!age?.over16) return;
  await prisma.user.updateMany({ where: { id: userId, ...(age.how === "apple" ? { OR: [{ ageHow: null }, { ageHow: "said" }] } : { ageHow: null }) }, data: ageData(age) });
}
