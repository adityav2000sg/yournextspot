/**
 * Founding creators: people we invited who said yes. They get the founding card (stamp, share colours, deep red
 * finish) and Chili Pro until `until`. It's a gift: nobody is paid and nobody has to post.
 * Add a line with the code they sent us (every account has one, shown in the app as "Your code"), or their @username
 * (lowercase, no @) if that's what they sent.
 * Keep the order: a creator's founding number is their place in this list, so add new ones at the end.
 * This repository is public: prefer the username, which is already public, over their friend code.
 */
export const FOUNDING_CREATORS: ({ code: string; until: string } | { username: string; until: string })[] = [
  { username: "cheechin.chew", until: "2027-12-31" },
];
