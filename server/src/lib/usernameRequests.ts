import { prisma } from "../prisma.js";
import { sendAdminEmail } from "./email.js";
import { pushToEditors } from "./editors.js";

/**
 * Is this (cleaned) username someone else's? Also yes for a name an editor moved someone off: it stays held for them,
 * so nobody can pick it up and pass as them.
 */
export async function usernameTaken(username: string, userId: string): Promise<boolean> {
  const [user, held] = await Promise.all([
    prisma.user.findFirst({ where: { username, id: { not: userId } }, select: { id: true } }),
    prisma.usernameRequest.findFirst({ where: { oldUsername: username, status: "approved", userId: { not: userId } }, select: { id: true } }),
  ]);
  return Boolean(user || held);
}

/** Tells Chili's editors (ADMIN_EMAILS) someone asked: an email, and a push to their phones. Never throws. */
export async function tellEditors(r: { oldUsername: string; username: string; reason: string | null }) {
  const line = `@${r.oldUsername} would like to be @${r.username}.`;
  try {
    await sendAdminEmail(`Username change: @${r.oldUsername} to @${r.username}`,
      [line, r.reason ? `Their words: ${r.reason}` : "", "Say yes or no in Chili: Profile > Reports."].filter(Boolean).join("\n\n"));
  } catch (e) { console.warn("Username request email failed:", e); }
  await pushToEditors({ title: "Username change asked", body: `${line} Profile > Reports.` }, `username-${r.oldUsername}`);
}
