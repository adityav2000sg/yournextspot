# Chili 1.3.6 (74): two growth features for the iPhone app

Base: `native-app` (da62e80, 1.3.6 (73)). Work in your OWN git worktree (another session uses ~/YourNextSpot).
Branch `claude/growth-1-3-6`, PR into `native-app`, merge once it builds cleanly for every target. Never touch `main`
(the server side is done from the cloud). 73 was never submitted; 74 replaces it.

Rules: Ember design (docs/ember/EMBER.md). No emoji, no confetti, no streaks, nothing tilted, no tiny all-caps text,
nothing crowding a primary button. Copy covers restaurants, cafés AND bars. Every new string goes in the String
Catalogs in en, es, es-MX (if the catalog has it), pt-BR, pt-PT (tu) and pl. Reduce Motion, VoiceOver and large text
work. App Clip rules (#if !APPCLIP) still apply. Add demo states (-demo) for each new screen.

## 1. Crew links: one link brings in the whole group chat

Today you can't start a crew without friends, and each person must be your friend first. That is a dead end for a new user.

### Server contract (going live from the cloud today)
- `POST /crews` accepts `{name, memberIds: [], link: true}`: with `link: true`, zero friends is fine. -> `{id}`
- `POST /crews/:id/link` (signed in, a member) -> `{url, text, expiresAt}`. Same link each time until it runs out (30 days).
- `DELETE /crews/:id/link` -> 204. Turns off every link into this crew.
- `GET /crew-links/:token` (no sign-in needed) -> `{crew: {name, count}, inviter: "Aditya"}` or 404.
- `POST /crew-links/:token/join` (signed in, body `{}`) -> `{crewId, name, friend: {id,name,avatarVersion}, joined: Bool}`.
  Makes you friends with whoever sent the link and puts you in the crew. Already in: `joined: false`, still fine.
  404 run out, 409 full crew, 400 your own link when you're somehow not in the crew. Show the server's `error` words.
- **The link is an invite link with a crew on it:** `https://<host>/invite/CODE?k=KEY&c=TOKEN`, app form
  `yournextspot://invite/CODE?k=KEY&c=TOKEN`. TOKEN matches `^[A-Za-z0-9_-]{16}$`. Older apps ignore `c` and just make you friends.

### App
- `InviteAsk` gets `crew: String?`. `handle(url)`, `HookStep.parse`, the paste button and `invite.waiting` carry it all the
  way through: `invite.waiting` becomes `[code, key, crewToken]`; keep reading old two-item values. Go through EVERY reader and
  writer of `invite.waiting`, including FriendsStep, which accepts the invite and removes it: the crew must be joined there too.
- When a crew token is present, call `/crew-links/:token/join` INSTEAD of `acceptInvite` (it befriends too). If it returns 404
  or 409, fall back to `acceptInvite(code, key)` and show the server's words. On a network failure keep it waiting; never lose it.
- The "that's your own invite" check: with a crew token that is yours, just open the crew.
- InviteAskCard with a crew: "Aditya wants you in Thursday dinner lot", "6 of you so far. You'll be friends with Aditya and
  share a list, a map and whose turn it is to pick." Button "Join the crew". After joining, open the crew page.
- HookStep / FriendsStep: when a crew is waiting, name it ("Join Thursday dinner lot").
- Start a crew: friends are optional. With none, replace "Add friends first..." with "Name it, then drop the link in your group
  chat." Button "Start the crew". Send `link: true` when nobody is picked, and open the share sheet as soon as it's made.
- Crew page: a clear "Send the link to the group chat" button under the header while there are fewer than 4 members, and
  always in the menu and at the top of Add people. Menu also has "Turn off the link" with a confirm anchored to it.
- Share: the server's `text` for messages. The URL must be the last thing in it.
- Friends tab with zero friends: "Start a crew" sits high, as the quickest way in.

## 2. "27 in 2027": a yearly goal people post

Generic by year: "<yy> in <yyyy>", so next year is "28 in 2028". A goal, NOT a streak: nothing breaks, nothing is lost, no guilt.

- Counts places whose FIRST EVER visit is in that year (all restaurants, cafés, bars), each place once. Reuse the
  "new spots this month" logic. "Just me" visits count for you but are left out of anything shared.
- Available from 26 December for the year ahead ("Starts 1 January"), then all year.
- Set it: default is the year number (27), with quick picks "12, one a month", "27 in 2027", "52, one a week", and your own
  number (1 to 366). Stored per account and year on the phone. Change or remove it from the same screen.
- Home: one compact card. No goal yet: "27 new spots in 2027. In?" with "I'm in" and a quiet dismiss that lasts the year.
  With a goal: "9 of 27" with a filling ember bar and what's next. Hide the ask in onboarding and for the first session.
- After logging a new spot: a line on the after-log screen, "Spot 9 of 27". At the goal: a proper moment (reuse the card sheen
  and haptic), then "Go for 52?".
- Goal page: count, the spots so far as photo tiles in order, how many are left, Share.
- Share card: a new StoryKind in StoryCards.swift, same 1080 x 1920 canvas and safe zones, same Instagram hand-off.
  Before the year has a spot: big "27 in 2027", "27 new restaurants, cafés and bars. Who's in?". After: "9 of 27" with the
  latest three names. CTA as the other cards (get Chili, add me: CODE).
- Tests or a debug check for the count: a revisit doesn't count, a place first logged in 2026 doesn't count, a deleted visit
  un-counts, time zones around New Year use the visit's local date.

## Then
1. Run the pre-upload build check (PR 352) and build all targets.
2. Smoke test in the simulator: open a crew link signed out, through onboarding, to the crew page; start a crew with no friends; an old
   two-item `invite.waiting`; set a goal, log a new spot, share the card. Light and dark, Spanish, largest text.
3. Update the "New in Chili 1.3.6" card: crew links and the goal go first.
4. Bump to 1.3.6 (74). Archive. Upload to TestFlight ONLY. Do not create an App Store Connect version or submit for review.
5. Report: PR number, build number, what you tested and what you couldn't, and screenshots in a private artifact (never push
   unreleased screenshots to the public repo).
