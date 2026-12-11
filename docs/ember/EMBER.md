# Ember: Chili's design system (1.3.1)

Boss approved Ember on 11 Dec 2026, 11:15 SGT: "build this as 1.3.1 plus previous fixes and make sure the interaction design of each and every button also follows the ember design and is consistent with what you have designed here. The entire app look and feel should be unified. Don't cut out any existing transitions and good work already done."

The pictures in `screens/` are the target. The HTML in `source/` has the exact CSS each value below came from (`ember-full-pages.html` is the newest; open it in Safari to inspect any element).

| File | What it is |
|---|---|
| screens/00-ember-direction-board.jpg | The direction board: palette, glass, poster type, rules |
| screens/01-home-first-screen.jpg | Home, first screen |
| screens/02-friends-first-screen.jpg | Friends, first screen |
| screens/03-home-full-page.jpg | Home, the whole scroll (the orange tick marks the end of screen one) |
| screens/04-friends-full-page.jpg | Friends, the whole scroll |
| screens/05-passport-full-page.jpg | Passport, the whole scroll (replaces the old Passport mock) |
| screens/06-place-page-approved.jpg | The spot page Boss approved (right phone, "Fixed") |
| screens/07-dark-vs-light.jpg | Home, Friends and Passport first screens, dark next to light |
| screens/08-home-light-full-page.jpg | Home in Ember Light, the whole scroll |
| screens/09-friends-light-full-page.jpg | Friends in Ember Light, the whole scroll |
| screens/10-passport-light-full-page.jpg | Passport in Ember Light, the whole scroll |

Never merge this branch. Code goes to `native-app` in normal PRs. No archive, no upload and no new App Store Connect version until Boss says so.

---

## 1. The five rules

1. **No title over a big box.** Boss's diagnosis: "It feels cheap because it's header followed by massive white card." Sections sit straight on the char ground, and each one is a different shape: a photo row, a podium, a giant number, a strip, a cloud of chips, a full-bleed band. `CardBox` with a `Theme.card` fill goes away from every main tab.
2. **Glass only floats.** Glass is for controls over the map or photos, the tab bar, and notification-style rows. It is never a container for a section.
3. **One poster line per screen.** One big Bricolage line with attitude ("Friday nights.", "Bring your people."), with a small sentence-case kicker above it. SF for everything else.
4. **Red is heat.** One ember spectrum runs through everything: cream, saffron, orange, chili, wine, char. The hotter something is (a better verdict, more visits, the main action), the hotter its colour and the more it glows. Keep the red accents.
5. **Keep every transition and animation that's already there.** That includes zoom transitions, staggerIn, CountUp, scrollReveal, spot-page parallax, the chili pull-to-refresh, the spice slider heat and haptics, the celebration, the globe dive and the heat map. Ember restyles them; it removes none.

Still banned: emoji, tilted elements, thin all-caps or letter-spaced capitals, purple and blue, Ken Burns or slow photo zooms, mascots, stamps, and chili heat levels.

## 2. Appearance: dark and light (Boss, 11 Dec 11:53 SGT)

Ember ships in BOTH modes. Dark ("Ember Night") is the hero; light ("Ember Light", screens/07-10) is cream with the same reds, glass and shapes. Keep the Profile Appearance picker (System / Light / Dark) and its `@AppStorage("appearance")` default. Do not lock the app to dark.

Every colour below is a dynamic token: one name, a dark value and a light value, resolved by the trait collection (`Color(UIColor { $0.userInterfaceStyle == .dark ? ... : ... })`). Nothing in a view picks a colour by checking the scheme itself.

These stay the same in both modes: the ember fill, wine bands (cream text on them), the Wallet card, photo tiles and photo cards (white text on their own scrim), the Hot Takes and Showdown bands, share images and posters.

### Light values

| Token | Light | Notes |
|---|---|---|
| char (ground) | #FFF5EA | Screens and sheets |
| ink | #1E1A16 | Main text |
| ink2 / ink3 | ink at 62% / 42% | |
| line | ink at 10% | Hairlines |
| kicker | #C2412A | |
| link, selected tab | #A3172B | Selected tab sits on wine at 8% |
| hot text (numbers, the 12) | #FF7A45 to #F0433A to #A3172B | Same idea as dark, deeper at the foot so it reads on cream |
| glass | white 86% to 66%, blur 22, saturation 180%, a 6% ink inner stroke, a soft warm shadow (rgb 90,30,20 at 12%, y10 blur28) | Ink text and icons on it |
| chip, selected | ink fill, cream text | Unselected chips are glass |
| segment | ink-6% track, white thumb with a 12% shadow | |
| map | Apple Maps standard (light) with muted colours; a cream fade at the top and the foot | Pins keep their kind colours with a white 2.5pt ring and a glow |
| photo bands (No. 1, both want to try) | fade to cream, ink text on the fade | |
| rank numerals | ink at 25% | |
| deck backs | #EADBD0 / #DCC6B8 | |
| avatar rings | cream (#FFF5EA) | |
| globe | cream sphere, warm land, ember dots for lit cities | source/globe-light.png |
| shadows | warm brown (rgb 80,30,20) at 12-20%, never grey | Dark mode has no drop shadows on the ground |

### Checks for both modes

- Every screen, sheet and alert, in Dark, Light and System. Switching mode while the app is open must not reset any screen.
- Reduce Transparency: glass becomes a solid (dark #241A18 as in Glass below, light #FFFFFF at 96%).
- Increase Contrast: ink2 and ink3 go up to 80% / 62%; hairlines to 18%.
- Red text on cream must pass 4.5:1 (use #A3172B or #C2412A, never #F0433A for small text).
- Widgets, the Live Activity, the Control and notification art follow the system mode.

## 3. Tokens (put these in Theme.swift, once)

### Colour

| Token | Value | Use |
|---|---|---|
| char | #0B0807 | Ground of every screen and sheet |
| ink | #F7EEE6 | Main text |
| ink2 | ink at 62% | Secondary text |
| ink3 | ink at 40% | Captions, labels, chevrons |
| line | rgb(255,236,220) at 10% | Hairlines between rows |
| kicker | #FF9A6E | The small line above a poster line |
| link | #FF8E7E | Text buttons ("Full ranking", "Verdicts"), the selected tab |
| saffronText | #FFC49A | Kickers on wine bands |
| emberHi / ember / emberLo | #FF8A5C / #F0433A / #A3172B | The ember fill (see below) |
| glow | #F0433A | Glow shadows |
| wine | #8E0F1E | Text on light buttons, deep reds |
| bandA / bandB / bandC | #3E0710 / #7A0D1C / #B71C31 | Full-bleed wine bands, a 118° linear gradient |
| heat spectrum | #FFF1E2, #FFC46B, #FF6A3D, #E5303F, #8E0F1E, #3A0710 | Scales and graphs |
| cream button | #FFF3E8 | The light button on wine bands (text in wine) |

Verdict colours, used for graph bars, pins and dots:

- Never again: no fill, a 1.5pt ink-16% outline
- Meh: #4A3D38
- Solid: #FFD28A to #FFB25A
- Would go back: #FF8E5E to #F0603A
- Obsessed: the ember fill plus glow

Kind colours, for map pins only. Each pin is a radial gradient lit from the top-left (35%, 30%):

- Restaurants: #FFB199 to #F0433A to #A3172B
- Cafés: #F2C9A4 to #C0844F to #7A4A2E
- Bars: #B9F0C0 to #4CB35E to #2F7D32

### Fills

- **Ember fill:** `RadialGradient` centred at (0.3, 0), with stops #FF8A5C at 0, #F0433A at 0.42 and #A3172B at 1, end radius about 1.4 times the width.
  - A 1pt top inner highlight in white at 38%.
  - Glow: `.shadow(color: glow.opacity(0.45), radius: 13, y: 8)`.
- **Glass over imagery** (map, photos):
  - On iOS 26: `.glassEffect(.regular.interactive(), in: shape)`.
  - Earlier iOS: `.ultraThinMaterial`, plus a white 17%-to-7% vertical gradient, a 1pt top highlight at 30%, a 1pt inner stroke at 10%, and a shadow of black 35%, radius 15, y 10.
- **Dark glass** (rows on char, the Tonight card, the tab bar):
  - On iOS 26: `.glassEffect(.regular.tint(Color(#2C1F1D).opacity(0.6)).interactive(), in: shape)`.
  - Earlier iOS: a gradient from rgba(44,31,29,.78) to rgba(24,17,16,.78) over `.ultraThinMaterial`, a top highlight at 16%, a stroke at 8%, and a shadow of black 50%, radius 20, y 16.
- **Reduce Transparency:** glass falls back to solid #241A18 with the same highlight.
- **Hot text:** big numbers and poster accents use a vertical gradient from #FFE6CF through #FFB37A (0.38) and #FF6A3D (0.70) to #E5303F, applied with `.foregroundStyle(LinearGradient)`.
- **Aura:** behind a hero (the Passport card, the Friends header), soft radial glows of #F0433A at 35-55% that fade to clear. Never a hard edge.

### Type

Bricolage is `Typo.display`; SF is everything else. Tracking on Bricolage is tight: about -3% of the size.

| Role | Font | Size |
|---|---|---|
| Giant number | Bricolage | 132 (Passport spot count), 76 (money, taste twin %) |
| Screen title | Bricolage | 34 |
| Poster line | Bricolage | 36 |
| Section title | Bricolage | 24-26 |
| Name on a photo | Bricolage | 22 (cards), 36-42 (full-bleed), 40 (spot page) |
| Row name | Bricolage | 21-27 |
| Kicker | SF semibold/bold | 14, sentence case, kicker colour |
| Body | SF | 15 |
| Secondary | SF | 13.5 (the app floor is 13) |

Keep Dynamic Type working; the app caps it at xxLarge.

### Shape and space

- Continuous corners everywhere.
- Capsules: every button, chip, pill and the tab bar.
- Radii:
  - glass controls on the map: 22 (44pt tall)
  - photo tiles: 24
  - friend photo cards: 28
  - the Tonight card: 30
  - notification rows: 24-26
  - thumbnails: 14-18
  - the Wallet card: 20
- Spacing:
  - page margin: 20 (glass controls over the map sit 12-14 from the edge)
  - between sections: 52
  - inside a section: 12-18
- Full-bleed bands (the Hot Takes, Showdown and photo bands) have no radius and no side margin.

## 4. Buttons and how they feel

Every button uses one of these. Replace `PrimaryButton`, `SecondaryButton`, `RoundIconButton`, `TagChip` and the ad-hoc red rounded rectangles with them. Keep `PressableStyle` as the engine and give each style its own pressed state:

| Style | Looks | Pressed | Haptic |
|---|---|---|---|
| **EmberButton** (the one main action per screen: Log it, Log round 2, Accept, Rate, Share invite link, New list, Make a plan) | Capsule, ember fill and glow, white SF semibold 15-17, heights 36 / 42 / 46 / 52 | Scale 0.96, glow radius halves, brightness -0.05, spring(duration 0.25, bounce 0.45) | `.impact(weight: .medium)` |
| **GlassButton** (secondary: Got a code?, From contacts, Enter a code, All 12 of your spots, filter menus) | Capsule, glass (or dark glass on char), white text | Scale 0.96, a white 10% overlay | `.impact(weight: .light)` |
| **RoundAction** (Home's Log it, Recommend, Surprise, Showdown; the spot page's Directions, Book, Call, Website) | 52-58pt circle, ember for the main one and glass for the rest, 12.5 semibold label under it | Scale 0.92, bouncier spring | Ember: medium. Glass: light |
| **IconCircle** (search, plus, share, close, back, profile) | 36-44pt glass circle, 19-20pt SF Symbol | Scale 0.92 | `.impact(weight: .light)` |
| **Chip** (filters: All 12, Restaurants, Cafés, Bars; areas) | 34pt capsule, glass. Selected: solid white with #2A060C text and a soft shadow | Selection slides with matchedGeometryEffect | `.selection` |
| **Segment** (Month / All time) | Glass track, white sliding thumb | Thumb springs across | `.selection` |
| **CreamButton** (on wine bands: Start one, Hot Takes play) | #FFF3E8 capsule or circle, wine text or icon | Scale 0.96 | medium |
| **TextLink** (Full ranking, Verdicts, Money, See all) | link colour, 15 semibold, a small chevron | Opacity 0.6 | none |
| **Row** (any tappable hairline row) | No box; a hairline between rows; ink3 chevron | A white 6% highlight across the row | `.selection` |

- Disabled: 45% opacity, no glow, no haptic.
- Destructive choices stay in system dialogs with `role: .destructive`, attached to their own trigger (the iOS 26 rule we already follow).
- Add to Wallet must stay Apple's own `PKAddPassButton` (Apple requires it); place it in the black style.

## 5. Motion

- Keep everything that exists (rule 5).
- New:
  - Map pins breathe: scale 1 to 1.08 with the glow 0.45 to 0.7, 2.4 s ease-in-out, repeating. Off with Reduce Motion.
  - Big numbers roll: `CountUp` or `.contentTransition(.numericText())`.
  - Cards and tiles spring under the thumb (PressableStyle).
  - New things fade in, never slide from the side. No tilt, ever.
- Haptics as in the table. The log flow's existing success haptic and slider ticks stay.

## 6. Screen by screen

### Home (screens/01, 03)

- **Map:** full-bleed at the top (about 560pt), dark muted standard style. It fades into char at the bottom and darkens a little under the status bar.
  - The heat mode (PR 185) and the globe dive keep working.
  - Pins are the glowing kind-coloured dots. The best few (Obsessed) show photo bubbles with an ember ring and a small point.
- **Over the map, on glass:**
  - the search field (44pt capsule) and the profile circle
  - the filter chips: All N, Restaurants, Cafés, Bars
  - the Tonight's pick card (this is PickRow's pick for right now) with an ember arrow
- **Four round actions:** Log it (ember), Recommend, Surprise, Showdown (glass). These carry DecideSection's Surprise and Showdown, so no feature is lost.
- **Lately:** photo tiles (132 x 168, radius 24, name and verdict on the fade). Title in Bricolage 24 with the count beside it.
- **"Every visit, day by day":** no longer a box.
  - It becomes a strip of the last 35 days: 6pt capsules, 8pt tall and grey on quiet days, 28pt and orange on one-visit days, 48pt with an ember glow on two-plus.
  - The heading row has the visit count and a chevron, and the dates sit under it.
  - Tapping it opens Route.visits as today.
- **Waiting on you** (OnYourPlate): a notification stack.
  - The front item is a dark glass row: thumbnail, kicker "From your calendar", name and day, "How was it?", and an ember Rate button.
  - Two ghost layers peek out underneath, with "2 more: …" below.
- **Your best in [city]** (BestOfCard):
  - Number one is a full-bleed photo with a giant hot "1" and the name in Bricolage 36 on the fade.
  - Numbers 2 and 3 are rows: a big grey numeral, a thumbnail and the name.
  - "Full ranking" is a link. A glass "All N of your spots" pill replaces the "All your spots" card.
- **Your lists:** photo decks (the photo with two darker layers peeking out above it) and an ember "New list" pill in the heading.
- **[City]'s talking about:** headline rows: a kicker with the source and time, a Bricolage 21 headline, and a thumbnail.
- **Make it yours:** a wrap of glass pills: Bring in Google Maps, Find bookings, Walk-past nudges.
- **The rest** (AppNewsCards, AwayCard, FirstThreeCard, SetupCard): dark glass notification rows, never boxes.

### Friends (screens/02, 04)

- **Header:** "Friends" in Bricolage 34, a glass search circle and an ember plus circle, over a soft red aura.
- **Requests:** one dark glass row each: avatar, name, "Wants to be friends · 2m", an ember Accept and a glass close.
- **Friends' latest spots:** big photo cards (152 x 200, radius 28) with the friend's avatar and name on top, and the spot name and verdict pill on the fade.
  - These replace the chips: tapping a card picks that friend and shows their panel below, as the chips do now.
  - The panel's ••• (remove, block, report) MUST stay visible; App Review relies on it.
- **League:** "This month's league" with the Month / All time segment.
  - The top three stand on a podium: you are ember and tallest when you lead, the others are glass.
  - Fourth place and below are plain rows.
- **Feed:** plain rows on the page (avatar, a bold name with the action, a time, a thumbnail or a "Say hi" pill).
- **"You and Priya both want to try"** (BothWantSection): a full-bleed photo band with the avatars, the spot in Bricolage 42, and an ember "Make a plan".
- **Add people, the friend code** (FriendCodeCard):
  - Kicker "Add people", poster "Bring your people.", then "Your code" with the code in Bricolage 50 in hot gradient.
  - Under it: an ember "Share invite link" (this replaces InviteRewardCard's button), a glass copy circle, then glass "From contacts" and "Enter a code".
  - Below that: "Anyone with your code can send you a request. You say yes."
- **Showdown** (ShowdownEntryCard): a full-bleed wine band with a faint giant "VS".
  - Copy: "Can't decide where to go?" and "Everyone swipes, the top four fight it out, and Chili names a winner."
  - Buttons: a cream "Start one" and a glass "Got a code?".
- **Empty and signed-out states:** a poster line plus one ember button on the aura, no box.

### Passport (screens/05)

- **Top:** no "Passport" title above a card (that was the cheap pattern).
  - A glass filter pill at the top left ("Everything" with a chevron; menu: Everything, Restaurants, Cafés, Bars).
  - Share and profile circles at the top right.
- **The card** (ArchetypeCard): metal, not flat.
  - NO MAP on it (Boss: "I don't like the map on the card").
  - Its base colour is the eating type's card colour from the server (`/me/archetype` `card`, lib/cardColours.ts), never a new palette.
  - On top of the base:
    - a fine noise grain at about 16%
    - a warm edge light at the top right
    - a soft diagonal sheen
    - the chili mark pressed in, large and cropped at the right edge: a tonal highlight plus a dark offset 1pt down-left
    - a 1pt top highlight
    - a big glow in the card colour underneath
  - Text on the card:
    - "chili" wordmark at the top left
    - a member number at the top right
    - the eating type in Bricolage 27
    - the first name
  - It stays put whatever the filter. Tapping it opens the eating type screen as now.
  - Under it sit `PKAddPassButton` and "Collecting since October 2026".
- **Hero numbers:** a giant hot "12" with "spots, and a lot of opinions." Then visits, cities and areas in a row split by hairlines.
- **Hot Takes:** in season, a full-bleed wine band with a faint giant "2026", "December only", "Hot Takes 2026", "Your year, ranked and roasted." and a cream play circle. The teaser in November takes the same shape.
- **Critic type** (CriticBlock): poster "You're an “obsessed” kind of person." with the word in hot gradient.
  - Below it, five capsule bars (Never, Meh, Solid, Go back, Obsessed) sized by count, coloured by verdict, with the count above each. The top one glows.
  - Then the critic line and a "Verdicts" link, which opens the Verdicts screen as now.
- **Peak hunger** (HungerBlock): poster "Friday nights." Seven orbs for Monday to Sunday, sized and heated by visits; the peak day glows. Then one sentence.
- **What you order** (CraveBlock): menu rows. A Food / Café / Drinks label, the dish in Bricolage 27, "Mostly at …" under it, and the count ("3×") in link colour on the right. Tapping opens AllDishesView.
- **Your world** (CitiesBlock):
  - Poster "3 cities, 2 continents."
  - A real dark globe: reuse the globe-dive MapKit globe, non-interactive, muted, with glowing ember annotations and glass labels (city name and spot count). Reference look: source/globe.png.
  - Then city rows: the name in Bricolage 25, "0.10% explored", and a 4pt heat track under each.
  - The OpenStreetMap footnote and the "By country, and by kind" link stay.
  - The old Singapore dot map goes.
- **Areas** (StampsBlock): poster "16 areas, and Bugis is home." A wrap of area chips: the top area ember, the next two orange glass, the rest glass. "All N areas" opens AllAreasSheet.
- **Personal bests** (BestsBlock): a 2 x 2 grid split by hairlines, no boxes. Each cell has a label, a Bricolage 28 value and a caption.
- **Partner in crime** (CrewBlock): a 104pt avatar in an ember conic ring with glow, the name in Bricolage 42, and the detail and foot lines. Tie copy is unchanged.
- **Taste twin:** two overlapping avatars and a giant hot "82%", the agreement sentence, then "You both love" and "Where you part ways", each with a thumbnail.
- **Money** (MoneyEntryCard): a giant hot "S$412", "this year / S$46 a go", and twelve month bars, with the peak month in ember and glowing. "November did the damage: S$188." and a "Money" link. The Money page itself gets the same language.

### The spot page (screens/06, right phone)

- A full-bleed photo with no pills on it. The name is in Bricolage 40 where the photo fades out. Under it: "Bar · Gin and champagne · Bugis", then a verdict dot and "Obsessed · been once".
- Glass circles over the photo for back, share and save. Parallax stays.
- Four RoundActions (glass): Directions, Book, Call, Website.
- Hairline rows: Hours, You had, Last went, Friends (avatar and verdict), What people are saying, then the rest of today's details.
- A sticky ember capsule "Log round 2" (52pt) with glow at the bottom.

### Everything else

Apply the same language to:

- the log flow and the after-log moment (MomentHeadline stays)
- search
- Showdown (lobby, swipe, face-off, winner)
- Hot Takes
- the new onboarding (PR 177, which stays unmerged until Boss OKs it)
- Profile and settings
- MySpots and the master visit list
- Lists
- the Money and Verdicts pages
- the eating type screen
- import, receipts, the calendar sheet, FriendProfile, sheets and alerts

How it applies:

- Char ground, with no white or `Theme.card` boxes.
- Forms and settings become hairline rows on char, grouped by a small kicker, not inset grouped lists.
- Sheets: char background, the system grabber, and a glass close circle.
- The primary action on each screen is an EmberButton; everything else is glass.
- The tab bar stays the system TabView (Liquid Glass on iOS 26), tinted to the link colour. Selected tab: link colour.

## 7. Order and checks

1. Theme foundation:
   - tokens
   - EmberButton, GlassButton, RoundAction, IconCircle, Chip, Segment, CreamButton, TextLink and Row
   - glass modifiers with fallbacks
   - hot text and aura
   - the dark lock
   - swap every existing button onto the new styles
2. Home. 3. Friends. 4. Passport. 5. The spot page. 6. A sweep of every other screen and sheet.

Each step is one PR on native-app that builds the app and the App Clip cleanly, then merges. After each one, capture the screen on a spare simulator (`-demo`) and push the PNGs to a throwaway branch so they can be checked against these mockups. No archive, no upload.
