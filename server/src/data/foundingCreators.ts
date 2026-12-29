/**
 * First Edition, the first way we gave it: people we invited who said yes. They get the First Edition card (never call it
 * "founding" to them, and never give it a number or a limit), every invite reward, and Chili Pro until `until`. It's a
 * gift: nobody is paid and nobody has to post.
 * DON'T add anyone here. New people are given theirs from the app (Growth > First Edition, routes/editions.ts), which
 * keeps names and codes out of this public file.
 */
export const FOUNDING_CREATORS: ({ code: string; until: string } | { username: string; until: string })[] = [
  { username: "cheechin.chew", until: "2027-12-31" },
];
