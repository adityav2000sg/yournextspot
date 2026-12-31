# Chili's design system: one scale

Every screen is built from these sets. `scripts/design-check.py` runs on every push that touches the app
and fails on anything new outside them. What was already off on 30 December 2026 is counted in `scripts/design-exceptions.json`: those
numbers can only go down. Exempt, because they are drawn at a fixed size: share posters, the Wallet card, the year video, widgets.
**A page someone reads and taps is never exempt**, also when it lies over a photo or a film: Pro, Hot Takes and going Pro count.

## Titles: Bricolage, six sizes, each drawn for its size

| Token | Size | Font file | Tracking | For |
|---|---|---|---|---|
| `Typo.poster` | 76 | BricolageChili76 | -1.4 | a spot's name with no photo, one number on a screen |
| `Typo.hero` | 56 | BricolageChili56 | -0.9 | the after-log line, a full-screen moment |
| `Typo.large` | 40 | BricolageChili40 | -0.5 | tab titles, a name over a photo |
| `Typo.title` | 30 | BricolageChili30 | -0.2 | a screen's title, a Passport statement |
| `Typo.section` | 24 | BricolageChili24 | 0 | a section's heading |
| `Typo.group` | 20 | BricolageChili20 | 0 | a group on a form or sheet, a small number |

Each cut also carries Arabic letters (IBM Plex Sans Arabic, set to fit Bricolage's line), put in by `scripts/arabic-titles.py`. Run it again
on any new cut, or iOS draws Arabic names in a font of its own that can be far taller than the line.

Never squeeze further by hand: tracking belongs to the token (`.typo(.title)` sets font and tracking together).
One exception, and only this one. **The spot count** at the top of Passport is sized to the words beside it, not to the scale:
its digits run from the top of the tallest letter on the first line ("spots,") to the baseline of the last ("of opinions."),
drawn from the 76 cut (`BlockNumber` in PassportEmber.swift). Where the words don't fit beside it, it stacks at `Typo.poster`.

**A page has one lead line.** On a spot's page: the name at 40, your verdict (or the friend's, before you've been) at 30, and every other
heading at 20 (`.environment(\.titleStep, .group)`). Then 17 for what you read and 15 for the line under it. Nothing in between.

All six follow the reader's text size. Two sizes never sit next to each other with less than one step between them.

## Text: SF, four sizes

17 body and row titles, 15 second lines, 13 captions, 11 tab labels and photo credits only. Weights: regular, medium, semibold.
Numbers in a column are tabular and right-aligned in a fixed column.

**Which one goes where**

| What | Size |
|---|---|
| A row's title, a sentence to read, what's typed in a field | 17 |
| The line under a title or a name, always | 15 |
| Only a note: small print under a button, a time, a label under a round picture | 13 |
| Tab labels and photo credits | 11 |

Nothing shrinks below these: `minimumScaleFactor` may never take words under 13. Let them wrap instead.

## Space

The scale is 4, 8, 12, 16, 20, 24, 32, 48. Each step has its own job, so the same thing is the same distance everywhere:

| Where | Room |
|---|---|
| The sides of every page (`Theme.margin`) | 20 |
| Above a part of a page with its own heading (`Theme.section`) | 32 |
| Above a card with no heading | 24 |
| Above something that belongs to what's over it | 12 |
| Between a heading and what it heads | 12, or 16 before a picture |
| Inside a card, all round (`Theme.cardPad`) | 16 |
| Above and below the words in a row | 12, or 8 beside a picture |
| Between a title and the line under it | 4 |
| Between a picture and the words beside it | 12 or 16 |
| 48 | full-screen moments only |

**Rooms add up.** A stack's 16 and a row's own 12 are 28 on the phone. Count what's seen, not what's typed: leave the room in one place.
No gap is worked out from the screen's size (`28 * u`): it lands on a different number on every iPhone.

Lines between rows start exactly where the row's words start (`.words()` on the words, `.lineBelow()` on the row), or at the row's own left
edge. Never at a number typed in by hand.

## Controls

- Separate rows of pills or controls sit 16 apart (12 on a phone under 700 pt tall). Pills in one row: 8 apart, 16 inside when there's room.
- Buttons are 52 high (the main one on a page, and a search bar) or 44 (every other one). No third height.
- A small button never sits alone under text: beside it at the right, or full width underneath.
- A row of numbers is centred in equal columns that match the card above it.
- A big number beside words is exactly as tall as the words (`BlockNumber`).
- A picture or logo above text that can grow measures where the text starts, and stays clear of it.
- A line between rows starts where the words start.
- Close sits top left on every sheet and full-screen page. The right side is for what you do there: share, menu, save. Only a small card or
  banner inside a page keeps its X top right.
  Hot Takes is a story, and a story's X is top right, as in every app that has them.
- A row that runs to the screen's edges bleeds by exactly `-Theme.margin`, so its first card lines up with the words above it.

## Colour

- Flat chili (`Ember.yes`) for the main action and for special moments. No gradient bands, no gradient-filled numbers or words, no glow.
- Light and shine belong to the Chili card only.
- The one other gradient: a spot with no photo wears its kind's colour, lit from the top right, all inside one hue (`KindLight`).
- Never on a small tile (Boss, 31 Dec 2026): Lately, Your lists and the year's goal use a plain card with dark words when there's no photo (`VisitTile`).
- Text is `ink` or `ink2`. `ink3` is for shapes, never for words (2.6:1 on cream).
- Two families of colour, and they share honey and red:
  - Kind: red restaurant, honey café, green bar. On map pins, chips and a spot with no photo.
  - Verdict: ash, pale straw, honey, hot red, deep red, ripening like a chili. None of them is green: green reads as good.
- So a verdict's colour never appears alone: its symbol or its word is always right beside it. No bare dots, no bare bars.
- Symbols and words on straw and honey are dark ink (`rating.on`), never white.
- The heading face is Bricolage throughout. It is named in one file, `Shared/BrandFace.swift`; no screen names a font.

## Pictures for a spot, in order

Your photo, the spot's own website, Wikimedia Commons, then its name on its kind's colour. All free, so everyone sees the same thing.
Street view is never a picture for a spot; it sits next to the address, to help you find the door.

## Motion

Something moves because you did something, once. Loops are for waiting only. `Weight.settle` and `Weight.fade` for everyday screens.

## Fewer things

- Nobody and nothing is listed twice on a screen.
- One row of filters at most; the rest go in one menu.
- No coloured label above a heading. No icon in a tinted square on every row. No facts strung together with dots.
- No grid of small number boxes: one result, said in a sentence.
- No word is ever cut short with dots: shorten the sentence or let it wrap.
