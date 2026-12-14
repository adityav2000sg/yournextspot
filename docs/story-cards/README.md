# Instagram story invite cards (1.3.3 redesign)

Three 1080x1920 looks for the friend-invite story. Spec for the app build:

- Safe zones: keep content between y 260 and y 1560 (Instagram's top bar and reply bar). The hue backdrop fills the whole canvas.
- Backdrop: the plate colour plus 3 big blurred radial blobs (blur ~150 px) and a faint grain at 7%.
- Glass: a white 13% to 6% vertical gradient, a 1.5 px white border at 16%, an inner top highlight, and a soft drop shadow.
- Fonts: Bricolage SemiBold for headlines (tracking -0.04em), Inter 500/600 for the rest. Sentence case, no all-caps.
- Bottom CTA pill, the same on all three: app icon, a hook line, "Free on the App Store", and on the right "Add me" + CODE.

A. Your type: "Aditya is" / the type title / the type line, the person's own lit card (Card-<type> art) with "chili" top left and name + finish bottom left, stat pills, CTA "What's your type?".
   Backdrop blobs come from the card's own colour family.
B. Taste match: "How close is your taste to mine?", profile photo (or monogram) on the left, dashed "You" circle on the right, a glowing saffron-to-chili line, a giant gradient "?%", stat pills, CTA "Find out on Chili".
C. Steal my list: "Steal my list.", "My N favourite spots in X cities, ranked.", a glass list with ranks 1-3 clear and 4-5 blurred, a "+ N-3 more when you add me" glass pill, CTA "Get my list on Chili".
   Only spots the person rated count. Kind dots use the kind colours.

render.js is the Playwright source; the PNGs are the renders.
