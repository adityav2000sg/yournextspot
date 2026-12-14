# Kind placeholders: free Lottie set, recoloured to Ember

Boss's picks (14 Dec): restaurant = stove-stir, café = Charl Justine's coffee bar, bar = bar-friends.
All three are free LottieFiles animations under the Lottie Simple License (commercial use and edits allowed, no credit required).
Originals and SOURCE.md: branch claude/kind-lottie-candidates-1797247893, native/assets/kind-lottie/candidates/.

| Kind | File | Source | Notes |
|---|---|---|---|
| Restaurant (chili) | cook-stove-stir-ember.json | cooking-RYDY3X5UWE, Dev Ashish Deval | vector, 1000x1000, 7 s loop; teal pot/blue now cream/brass, shirt chili, apron wine |
| Café (honey) | cafe-coffee-bar-ember.json | coffee-shop-barista-7aJ28uvqMk, Charl Justine Santiago | raster pieces embedded as base64 PNG (lottie-ios plays these), 488x366, 2 s loop; peach background blob layer REMOVED; blue cap/jumper hue-shifted to honey (recolor_cb.py), greys mapped to cream/char |
| Bar (lime) | bar-friends-ember.json | bar-friends, Panda Pixels | vector, 5000x3000 with wide margins, 9.8 s loop; teal shirts/trousers now sage lime, lamp light warm, outlines wine |

The background is transparent in all three: the view supplies the Ember card colour, so they work in dark and light.
Content boxes (for cropping in-app, measured at 600/720/600 px renders): cook roughly the whole canvas; café centre ~65% of width; bar centre ~80% x 58% (x 10-90%, y 21-79%). Use aspectFit on the content, not the full canvas, for the bar.

Preview: kind-scenes-free-set.mp4 (dark row, light row).
Tools: tools/lottiecolor.js (list / apply hex map), tools/render.js (lottie-web + Playwright to mp4), tools/recolor_cb.py (raster hue shift).
