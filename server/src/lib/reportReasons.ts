/** What a report can be about. The app's own words for them are in ReportReason (ChatView.swift). */
export const REASONS = ["child", "illegal", "under16", "shows-me", "inappropriate", "spam", "harassment", "misleading", "other"] as const;
export type Reason = (typeof REASONS)[number];

/** Higher is looked at first, and replaces a lower one from the same person. A child being harmed comes before everything. */
export const weight = (reason: string) => (reason === "child" ? 3 : reason === "illegal" ? 2 : reason === "under16" || reason === "shows-me" ? 1 : 0);

/** The start of an editor's alert, when it can't wait. No names: it shows on a lock screen. */
export function urgentTitle(reason: string): string | null {
  return reason === "child" ? "A child may be in danger: look now" : reason === "illegal" ? "Reported as illegal: look first" : null;
}
/** The same reasons in plain words, for the editors' email and list. */
export function inWords(reason: string): string {
  return ({ child: "a child is being harmed", under16: "they're under 16", "shows-me": "it shows somebody without their permission" } as Record<string, string>)[reason] ?? reason;
}
