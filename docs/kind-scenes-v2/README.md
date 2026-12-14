# Kind scenes v2 (cook, barista, bartender)

Reference for porting to SwiftUI Canvas + TimelineView. scenes.js is the source of truth: open page.html and call draw(t, 'dark'|'light').
- One scene is 1200 x 500 logical units. The counter top is at y = 380. Scale to the view and clip to its rounded rect.
- person(): a 2-bone IK arm (upper 98, forearm 90). The torso rotates about the waist pivot (lean), and the head tilts.
  The draw order is: back arm, torso, head, front arm, then the counter, then objects on the counter, then the hands drawn again over what they hold.
- Loops: restaurant 4 s (two wok tosses), cafe 5 s, bar 5 s. Each function takes t modulo its loop, so they loop seamlessly.
- Physics: food on a parabolic arc, the cup slides with constant friction (v0 = 2d/T), the garnish falls ballistically (g = 1800), and the flame flares with the wok lift.
- Light mode: theme.outline strokes the torso; glass uses theme.glass.
- Small sizes (under 120 pt tall): a still at t = 2.65 (restaurant 1.3), cropped to the action. Reduce Motion gives the same still. Pause off screen, 30 fps cap.
