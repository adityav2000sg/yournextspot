import { inWords } from "./reportReasons.js";
import { Resend } from "resend";
import { env, hasEmail } from "../env.js";

const resend = hasEmail ? new Resend(env.resendApiKey) : null;

/** Every email comes from "Chili", whatever name OTP_FROM_EMAIL still carries. Only its address counts. */
export const fromChili = (from: string) => `Chili <${from.match(/<([^>]+)>/)?.[1] ?? from.trim()}>`;

/** Resend answers with an error rather than throwing one: log it, and say whether the email went. */
async function deliver(mail: { to: string | string[]; subject: string; text: string; html?: string; replyTo?: string }): Promise<{ delivered: boolean }> {
  const { error } = await resend!.emails.send({ from: fromChili(env.otpFromEmail), ...mail });
  if (error) console.error(`[email] "${mail.subject.replace(/\d{6}/, "******")}" wasn't sent: ${error.message}`);
  return { delivered: !error };
}

export async function sendOtpEmail(to: string, code: string) {
  const subject = `Your Chili code: ${code}`;
  const text = `Your Chili code is ${code}. It expires in 10 minutes. If you didn't ask for it, ignore this email.`;

  if (!resend) {
    // Dev fallback: print to console so login works without an email provider.
    console.log("\n==============================================");
    console.log(`  OTP for ${to}: ${code}  (expires in 10 min)`);
    console.log("==============================================\n");
    return { delivered: false as const };
  }

  return deliver({ to, subject, text, html: otpHtml(code) });
}

export function otpHtml(code: string) {
  // Chili's Ember look: char ground, warm ink, one ember line. Inline styles only (mail apps strip <style>).
  return `
  <div style="font-family:-apple-system,BlinkMacSystemFont,'Helvetica Neue',sans-serif;background:#0B0807;color:#F7EEE6;padding:40px 32px;border-radius:24px;max-width:440px;margin:auto">
    <p style="font-size:15px;font-weight:700;color:#FF9A6E;margin:0 0 8px">Chili</p>
    <h1 style="font-size:26px;line-height:1.1;margin:0 0 20px;font-weight:700">Your sign-in code</h1>
    <div style="font-size:40px;font-weight:700;letter-spacing:.12em;color:#FFF3E8;background:#1A1312;border:1px solid #F0433A;border-radius:18px;padding:18px;text-align:center">${code}</div>
    <p style="color:rgba(247,238,230,.62);font-size:14px;line-height:1.45;margin-top:18px">It expires in 10 minutes. If you didn't ask for it, ignore this email.</p>
  </div>`;
}

/** A plain note to one person, that they can answer. */
export async function deliverPlain(to: string, subject: string, text: string, replyTo: string): Promise<{ delivered: boolean }> {
  if (!resend) {
    console.warn(`[email] "${subject}" not sent: no email provider.`);
    return { delivered: false };
  }
  return deliver({ to, subject, text, replyTo });
}

/** Tells whoever looks after Chili that someone reported a post or a person. Ids only, plus the reporter's words. */
export async function sendReportAlert(r: { id: string; reason: string; details: string | null; visitId: string | null; reportedUserId: string | null }) {
  const to = env.reportsEmail || env.adminEmails[0];
  const text = [
    `Someone reported ${r.details?.startsWith("Crew: ") ? "a crew" : r.details?.startsWith("Message: ") ? "a message" : r.visitId ? "a post" : "a person"} on Chili (${inWords(r.reason)}).`,
    r.details ? `Their words: ${r.details}` : "",
    `Report ${r.id}${r.visitId ? `, post ${r.visitId}` : ""}${r.reportedUserId ? `, person ${r.reportedUserId}` : ""}.`,
    "A reported post or comment is hidden from everyone until you decide. Look within 24 to 48 hours, sooner if you can: Apple's reviewers have asked other apps for 24.",
  ].filter(Boolean).join("\n\n");
  if (!resend || !to) {
    console.warn(`[report] ${text.replace(/\n+/g, " ")}`);
    return { delivered: false as const };
  }
  return deliver({ to, subject: r.reason === "child" ? "Chili report: A CHILD MAY BE IN DANGER, look now" : r.reason === "illegal" ? "Chili report: ILLEGAL, look at this first" : `Chili report: ${inWords(r.reason)}`, text });
}

/** A note to Chili's editors (ADMIN_EMAILS): the daily numbers, a failed restore drill. Console only without Resend. */
export async function sendAdminEmail(subject: string, text: string, html?: string) {
  const to = env.adminEmails;
  if (!resend || to.length === 0) {
    console.warn(`[admin email] ${subject}: ${text.replace(/\n+/g, " ").slice(0, 400)}`);
    return { delivered: false as const };
  }
  return deliver({ to, subject, text, ...(html ? { html } : {}) });
}
