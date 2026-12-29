# Ask Chili: build brief for the iPhone app

Branch `claude/pro-ask`, on top of native-app once trips, guide and prices are in. **Not merged until Boss has tried it.**
`prototype.html` beside this file is the source of the drawing Boss approved (photos and fonts taken out). Where this brief and the drawing differ, this brief wins. Type, spacing and colour follow `docs/ember/SYSTEM.md`.

## What it is
A tab of its own: Home, **Ask**, Friends, Passport. Icon: an outline drop, never a chili. One living piece of liquid metal that listens, becomes what you're asking about, looks, and gives the answer. There is no character and no face. It isn't a chat: no bubbles, no scroll of messages. One question, one answer, and the next question changes the screen.

Boss said no to: photo walls or flipping through photos, bars and charts, orbs that only pulse, a character, a chili icon, anything invented.

## How an answer is made
1. The question goes to `POST /api/native/ask/understand` `{question, today: "YYYY-MM-DD", previous: filters|null}`, which answers `{filters}` or `{filters: null}`. Only the question is sent. Wait 4 seconds at most.
2. `null`, slow or offline: use the word matching in `HistorySearch.swift` on the phone. The person never sees the difference as an error.
3. The app finds the answer with its own code from the person's visits, friends and real votes. **The model never writes an answer and never names a place.**
4. `previous` is the last filters, so "cheaper" or "what about Rome?" changes the answer instead of starting over. "New" clears it.

Already on the server, all under `/api/native`: `/friends/matches`, `/friends/city`, `/friends/nearby`, `/friends/together`, `/friends/:id/profile`, `/recs/rank`, `/recs/buzz`, `/trip/cities`, `/trip/guide`. On the phone: `HistorySearch.swift`, `SmartPicks.swift`, `Dishes.swift`, `BestDishes.swift`, `Trips.swift`. For a "places" question use `POST /ask/places` `{filters, city, country, lat, lng}` (`lat`/`lng` are the city's centre, or the person when `nearMe`; `city` can be left out then). It answers `{spots, total, crowd, unproven}`: up to six spots, best first, each with its votes, `been`, and `priceKnown`. Show three. `unproven` lists what nobody's vote speaks to ("halal", "quiet", "a table for 8"): say "check with them first" and never claim it. When `priceKnown` is false and they asked for cheap or special, say the price isn't known. Find each spot on Apple Maps before showing it, as Trips does; drop one that can't be found.

What each `intent` does:

| intent | Where the answer comes from | Shape |
|---|---|---|
| memory | Own visits: dish, note, place, person, date, city, verdict | One photo; two or three to choose from; or "it isn't logged" |
| places | Friends who've been, then people on Chili with the same taste (3 or more), then the big lists, then Google's crowd. Always say whose vote | Three picks, best first |
| count | Own visits only | That many little cups, glasses or bowls (12 at most), and the number |
| order | Dishes the person and friends wrote down at that place | The dish |
| opinion | Friends' verdicts, both sides when they disagree | Two halves pulling apart |
| friends | How many matching places each friend has logged | Up to four people, sized by how much they know |
| trip | Opens the trip builder with the city and dates filled in | Suitcase |
| safety | Never a yes. "Please ask them, not me." | Still, empty |
| vague | Asks for one more word | A question mark |
| offtopic | "Not my table." | Still, empty |

## Every state that must exist
- **First open, nothing logged.** Smaller shape, the title, and questions that work with no history.
- **Resting.** It breathes, and now and then becomes a cup, a glass, a slice of cake, then melts back.
- **Typing.** It starts to become what is being typed, before sending. Local words only; nothing is sent.
- **Looking.** Two true steps in words, such as "Looking through 30 places" with the real number. Shown for as long as it really takes, 0.9 s at least, so it never flashes.
- **Found one, two, three.** The metal flattens, the photo comes up through it and goes still. One: name, date, city, who with, verdict, their own note.
- **The dish was never written down.** Show likely nights: "Was it one of these?" and "Neither".
- **The photo may be of another dish.** Say so.
- **No photo.** The name on the kind's colour, by the photo rules in SYSTEM.md. Never a stock photo.
- **Never been there, friends have / friends haven't / no friends.** Say it, and say whose votes these are.
- **Few votes.** Show only the good ones: "Just two." **None:** "No votes in Hallstatt", and offer the nearest city that has some.
- **A private friend.** Never hint that they have visits.
- **Under ten places logged.** Say it gets useful around ten, and offer to add a few.
- **Offline.** Own visits still work. Picks say they need a signal.
- **Country with several cities and no hotel in the calendar.** Ask which city. Never add one.
- **Out of free asks.** Free: three a month together with picks. Searching by name is always free, and never uses one up. The found photo stays blurred with "Open with Chili Pro". A question that found nothing never counts.
- **Very long question, emoji only, another language, a place with an odd spelling.** All land in a state above.

## The living shape
**Build this first, on its own, and run it on a real iPhone before anything goes around it.** Boss asked whether it is real. Record frames per second, warmth and battery, and show him that build. The drawing is WebGL and has only been run on a computer without a graphics chip, so its speed on a phone is unknown.

- Metal shader, ray-marched distance shapes, ported from `LIQ` in the prototype. Shapes: resting, cup, bowl, coupe, pin, person, photo card, pizza, cake, question mark, suitcase, ring, fork, ice cream.
- One shape always finishes before the next starts. Springs, not fixed curves, so a new question can interrupt.
- Touch sends a ring across it, and it stretches towards a finger held near it.
- **Sharp edges matter: Boss saw pixels on his iPhone when the web drawing fell to a sixth of the screen's resolution.** Start at three quarters of the screen's resolution and never go below half. Change it only by measured GPU time, never by frame rate (a phone can be held at 30 frames a second however fast it is), and let it go back up. Keep the edge smoothing and pixel-wide normals from the prototype's shader. 60 frames a second on the oldest supported iPhone, 120 where the screen has it.
- **Battery:** stop drawing when the tab isn't on screen, when the app isn't active, and once an answer has gone still. When resting, 30 frames a second. In Low Power Mode or when the phone is hot, 30 at most, and no less than half resolution. Nothing may loop when nobody is looking.
- **Reduce Motion:** no orbiting drops and no wobble; shapes cross-fade.
- **VoiceOver:** the shape is one element that reads the state, and the answer is announced when it lands.
- If Metal isn't available, show a still picture of each shape.

## Words and layout
Title "Where to next?". Smart, short, dry; see the replies in the prototype. Never "I found 3 results". Names in full, never "…". At the largest text sizes the shape shrinks and the words win. Follow-ups are plain text, one row. The keyboard never covers the field, and the shape moves up with it. English, Spanish, Portuguese and Polish.

## Counting
`POST /api/native/pro/seen` with `from: "ask"` when the Pro screen opens from here. Never log the question itself.

## Done means used
On a small and a large iPhone, and one real iPhone for speed and battery: every state above, typed by hand, with 0, 4, 30 and 200 places logged, and two accounts for the friends answers. Record frames per second, and battery used in ten minutes. Report passed, fixed, not tested.
