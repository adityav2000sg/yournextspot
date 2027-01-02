import { prisma } from "../prisma.js";
import { env } from "../env.js";
import { firstToday } from "./onceADay.js";
import { pushToUser } from "./push.js";
import type { Alert } from "./pushText.js";
import { urgentTitle } from "./reportReasons.js";

/** A push to the phones of Chili's editors (ADMIN_EMAILS). True when it reached one. Never throws. */
export async function pushToEditors(alert: Alert, collapseId: string): Promise<boolean> {
  try {
    const editors = await prisma.user.findMany({ where: { email: { in: env.adminEmails, mode: "insensitive" } }, select: { id: true } });
    const sent = await Promise.all(editors.map((u) => pushToUser(u.id, alert, { thread: "admin", kind: "admin", collapseId, anyPhone: true })));
    return sent.some(Boolean);
  } catch (e) {
    console.warn("Editor push failed:", (e as Error).message);
    return false;
  }
}

/** What an editor's phone says about a new report. Shown on a lock screen, so no names and none of the words. */
export function reportAlert(kind: "message" | "comment" | "post" | "person" | "crew", reason: string, waiting: number): Alert {
  const what = { message: "a message", comment: "a comment", post: "a post", person: "a person", crew: "a crew" }[kind];
  return {
    title: urgentTitle(reason) ?? `Someone reported ${what}`,
    body: `${urgentTitle(reason) ? `It's ${what}. ` : ""}${waiting === 1 ? "1 report is waiting" : `${waiting} reports are waiting`} in Profile > Reports.`,
  };
}

/** Tells the editors about a report just in. Nobody can be told: that goes in the log, because somebody has to look. */
export async function tellEditorsOfReport(r: { id: string; reason: string; visitId: string | null; commentId: string | null; messageId: string | null; crewId?: string | null }) {
  const waiting = await prisma.contentReport.count({ where: { status: "open" } }).catch(() => 1);
  const kind = r.crewId ? "crew" : r.messageId ? "message" : r.commentId ? "comment" : r.visitId ? "post" : "person";
  if (!(await pushToEditors(reportAlert(kind, r.reason, Math.max(1, waiting)), `report-${r.id}`))) {
    console.error(`[report] ${r.id} (${r.reason}) reached no editor's phone. ${waiting} waiting.`);
  }
}

/**
 * Once a day, while a report has waited more than 20 hours: a reminder, so 48 hours never pass unseen. A start
 * only logs, so a deploy never sends one.
 */
export async function remindOfReports(now = new Date()): Promise<number> {
  const old = await prisma.contentReport.count({ where: { status: "open", createdAt: { lt: new Date(now.getTime() - 20 * 3_600_000) } } });
  if (old > 0) await pushToEditors({ title: "Reports are waiting", body: `${old === 1 ? "1 has" : `${old} have`} waited most of a day. Profile > Reports.` }, "reports-waiting");
  return old;
}

/** How many wait and how old the oldest is: a line in the log at every start, no ids and no names. */
async function logWaiting() {
  const [n, first] = await Promise.all([
    prisma.contentReport.count({ where: { status: "open" } }),
    prisma.contentReport.findFirst({ where: { status: "open" }, orderBy: { createdAt: "asc" }, select: { createdAt: true } }),
  ]);
  console.log(`[reports] ${n} open${first ? `, the oldest from ${first.createdAt.toISOString().slice(0, 10)}` : ""}.`);
}

export function startReportReminder() {
  logWaiting().catch((e) => console.warn("[reports]", (e as Error).message));
  let lastDay = "";
  setInterval(() => {
    const day = new Date().toISOString().slice(0, 10);
    // 06:00 UTC: 10 in the morning in Dubai, 14:00 in Singapore.
    if (new Date().getUTCHours() !== 6 || lastDay === day) return;
    lastDay = day;
    firstToday("reports", day).then((yes) => (yes ? remindOfReports() : 0)).catch((e) => console.warn("Report reminder failed:", (e as Error).message));
  }, 10 * 60_000).unref();
}
