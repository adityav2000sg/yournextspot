# Chili 1.3.3 growth + polish: app brief (from the "Make 1.3.3 polished and built to grow" thread)

Boss, 14 Dec 18:47 SGT: build everything in the plan doc (https://claude.ai/artifact/T8eoBnMJcvYqTwX1Nijh5b) into 1.3.3, except
languages (held for 1.3.4). iPad and Apple Watch ARE in. Branch names must be unique (claude/growth-<topic>-<n>), PRs into native-app.
The cloud builds the server (main). Server contracts are below; endpoints marked (LIVE SOON) land within hours. Build app-only
items first.

House rules still apply: no emoji, no tilted elements, no thin all-caps, nothing crowds a primary button, one card with rows
beats a stack, never show the same item twice, cheeky copy (no Gen Z/Aussie slang), restaurants + cafés + bars wording.

## App-only (start now)
- B1 Silent failures: ~220 `try? await` calls. Add one shared error toast ("Couldn't save. Retry") via ToastWindow; every
  data-changing call (friend request/accept, list edits, visit save/delete, reports, outings, reactions) either goes through
  the sync queue or shows the toast with Retry. Reads may stay quiet but must show a retry state instead of empty.
- B2 MetricKit: MXMetricManager subscriber; on didReceive diagnostic payloads POST each to /native/diagnostics (contract below).
- B4 Campaign tags on every App Store link: https://apps.apple.com/app/id6843389615?pt=<provider token if known>&ct=<source>
  ct values: invite, guest, list, city, hottakes, venue, showdown, clip, share-card, story. (pt can be omitted; ct alone is ok.)
- B5 Same place logged the same day: "You logged this today. Add to that visit?" (Add / Log separately).
- B7 Dynamic Type: move ~190 fixed font sizes to scaled ones (@ScaledMetric or relativeTo:); check XXL doesn't break Home/Passport.
- Q1 Pull to refresh on Home, Passport, Lists, Waiting on you, Leaderboard.
- Q2 Swipe actions on visit rows and list rows: delete (with undo), add to list, share.
- Q3 Multi-select in lists and My spots: move to list, delete.
- Q4 Search your own history: dish, note, friend, city, vibe (local, instant).
- Q5 Open now + distance sort for I want to go and every list; Home "Where now?" one tap = nearest open want-to-go spots.
- Q7 One tap on a friend's visit: add to I want to go with "From <friend>" as the reason (shown on the row).
- D1 Google Maps Timeline import (on-device): user exports Timeline JSON from Google Maps app (Settings > Location > Export
  Timeline data), shares/opens the file in Chili; parse semanticSegments/visits with placeLocation + semanticType/
  candidate placeId, keep food & drink visits (match via Apple Maps POI category near the lat/lng), group by place+day,
  review screen using the import-review rules (titled sections, ••• for bulk actions), date + meal slot only.
- D2 Swarm/Foursquare import: checkins JSON/CSV from Foursquare data download; same review screen.
- D3 Spotlight + Siri: index visits/lists in CoreSpotlight; App Intent "Show my best <cuisine/kind>".
- D4 One-file backup: export everything as a .chili (JSON) file and import it back (dedupe by clientKey).
- G1 Share sheet: share a TikTok/Instagram/any URL to Chili -> place goes to I want to go. Use the existing share extension
  work (PR 200 is still open: reuse or close it). Server reader below; fallback: OCR the shared screenshot + Apple Maps search.
- G5 Invite ladder in onboarding: "Who do you eat with?" step (contacts or share sheet with a prefilled text + invite link),
  skippable. Rewards: 1 friend = Founding stamp on the card, 3 = Ember + Saffron colours (exists), 10 = a new card finish
  "Scoville". Show the ladder in Friends (one card, rows). Do NOT gate the app on invites (Apple 3.2.2).
- iPad: TARGETED_DEVICE_FAMILY "1,2". Make every screen adapt (readable width, sidebar or tab bar, sheets sized), no stretched
  phone layouts. iPad screenshots needed later for the store.
- Apple Watch: small watchOS app. (1) "How was it?" rate your last unrated visit with the 5 verdicts, (2) I want to go nearby
  (open now first), (3) complication: spots this month. Share the sign-in token via the app group / WatchConnectivity.

## Server-backed (contracts; server built by the cloud)
- POST /api/native/diagnostics  body {kind: crash|hang|launch|disk|cpu, appVersion, build, os, device, signature, payload}
  Auth header optional. 204.
- POST /api/native/me/source  body {source: invite|guest|list|city|hottakes|venue|showdown|clip|appstore|other, ref?}
  Send once on first sign-in, from the link that opened the app (invite code, guest token, list token, city slug...). Ignored after 7 days or if set.
- GET /api/native/me adds: memberNo (Int, founding number: show "No. 0142" on the Chili card, Passport and share cards),
  invitedCount (people who joined through you), dietary (string[]).
- PATCH /api/native/me accepts dietary: [vegetarian, vegan, halal, kosher, no-pork, no-alcohol, gluten-free]. (Q6: Settings
  row + onboarding chip step; Recommend me/Explore/Where should we go filter or boost; place page shows "Fits you" chip.)
- GET /api/native/admin/growth (admins): {days:[{day,users,newUsers,dau,wau,mau,visits,newVisits,friendships,bySource}],
  cohorts:[{week,size,d1,d7,d30}], kFactor30d, sources30d:{...}, diagnostics:[{signature,kind,count,lastSeen,appVersion}]}
  Admin screen: charts (users over time, DAU/WAU/MAU, sources, retention table, viral factor, top crashes) + "Chili in numbers"
  1080x1350 image export.
- G7 push kind "joined" {userId}: open that person's profile with Add.
- G9 push kind "digest": open Friends feed.
- G10 Reactions + comments (LIVE SOON):
  POST/DELETE /api/native/visits/:visitId/chili  (one reaction: a chili. Toggle.)
  GET /api/native/visits/:visitId/comments -> {comments:[{id, by:{person}, text, createdAt, mine}]}
  POST /api/native/visits/:visitId/comments {text<=280}; DELETE /api/native/comments/:id (author or visit owner)
  Feed items + friend visit view gain {chilis, chilied, comments}. Push kinds "chili" and "comment" {visitId} open the visit.
  Report a comment: POST /reports with {commentId, reason}.
- Q8 Closed for good (LIVE SOON): POST /api/native/places/closed {key, name, applePlaceId?, lat?, lng?};
  POST /api/native/places/closed/check {keys:[...]} -> {closed:[keys]}. Dim closed rows, skip in picks; "Closed for good?" in place ••• menu.
- G1 reader (LIVE SOON): POST /api/native/links/read {url} -> {caption, author?, thumbnail?, names:[string], city?}
  App searches Apple Maps with names near city/current location, shows 1-3 matches to confirm.
- G2 Public lists (LIVE SOON): PUT /lists/:clientKey accepts shared: true -> list gets shareUrl (https://<server>/l/<token>).
  GET /api/native/lists/shared/:token -> {name, owner:{person}, items:[place]} for "Save all to Chili". Deep link
  yournextspot://list/<token> and universal link /l/*. "Steal my list" story card should use this URL.
- G4 Loved on Chili (LIVE SOON): GET /api/native/places/loved?key=<placeKey> -> {loved, obsessed, url}. On a loved place page:
  "Tell them they're loved on Chili" share row (sends the url, which has the sticker, QR and story image for the venue).
- G8 Hot Takes page (LIVE SOON): POST /api/native/hottakes/share {title, line, typeKey, stats:{spots,cities,countries},
  top:[{name, city}] (max 5)} -> {url}. Put the url on the Hot Takes share card + text.

# Round two (Boss 18:50 SGT, same "build it all into 1.3.3")
App-only:
- R3 "My year on the map" video: 15 s 1080x1920 (AVAssetWriter from a MapKit snapshot sequence or SwiftUI render): pins drop
  in visit order city by city, counters tick, ends on the Chili card + App Store link (ct=story). Share to Reels/TikTok/Stories.
- R4 60-second start in onboarding: grid of well-known spots in their city (from /api/native/recs/guide or list spots; server
  endpoint GET /api/native/starter?lat&lng -> 24 places, LIVE SOON). Tap = "been" (verdict asked later in a quick pass).
- R6 Camera log: point at a shopfront/menu, VisionKit DataScanner/Live Text -> Apple Maps search near you -> confirm -> log.
- Accessibility: full VoiceOver pass (labels, traits, grouping), 44 pt targets, first-use one-line hints for rank, verdict,
  Showdown (shown once each).
- S6 Scale test: 5,000 visits (seed via backup import D4). Page/cache Passport, Home, sync where slow.
- S7 Visit day: store/display the visit's local calendar date (no shifting when time zone changes); test across zones.
Server-backed (contracts, LIVE SOON):
- R1 Crews: POST /api/native/crews {name, memberIds} ; GET /api/native/crews ; GET /api/native/crews/:id -> {name, members,
  list:[place], map:[visits of members who share], match (group taste %), nextPicker:{person}} ; PUT /crews/:id {name?,
  addIds?, removeIds?} ; POST /crews/:id/list {place} DELETE /crews/:id/list/:key ; POST /crews/:id/picked (rotates whose turn);
  POST /crews/:id/leave. Push kind "crew" {crewId}. Mutual friends only.
- R2 Shared lists: PUT /lists/:clientKey accepts collaboratorIds:[userId] (owner only). GET /lists returns lists you collaborate
  on too (field owner:{person}, role: owner|editor). Editors PUT items. Push kind "list" {listId}.
- R5 Hot right now: GET /api/native/hot?city=<name>&lat&lng -> {places:[{place, logs, friends?}]} (last 14 days, min 3 people).
- S3 Comments and list names go through a word filter server-side; 400 {error} on blocked words. A comment reported twice is hidden.
- S4 Link sign-ins: POST /api/native/me/link {provider: apple|google, idToken} links another sign-in to this account; Settings >
  Sign-in methods lists them. GET /me adds signIns:[apple,google,email].
