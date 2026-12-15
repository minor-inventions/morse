---
status: superseded
superseded-by: [0075]
date: 2026-12-15
deciders: [Savi]
area: [ui, brand]
supersedes: [0066, 0070]
extends: [0031, 0061]
related: [0069]
code: [App/Mark.swift, App/Look.swift, App/PillView.swift, App/VoiceFace.swift, App/AppIcon.icon, App/Assets.xcassets, scripts/brand.swift, docs/brand/, scripts/dmg/]
---

# 72. Morse uses the companion across its icons

**Context.** The app icon and Control already show the companion. The plain dash
in the menu bar looked different from the icon people opened in Finder.

**Decision.** Use the same upright face wherever Morse shows its mark. Keep the
[app icon](0070-the-morse-app-icon-uses-the-control-companion.md) on warm paper.
In the menu bar, keep the two eyes cut out of the head and change the shape to
its left. A dot means idle, sound bars mean listening, three thought dots mean
working and an exclamation point means something went wrong. Switch the four
22 × 16 pt template images without animation.

Use the same marks in the popover, sidebar, setup and pill. Keep all decisions
in [ADR 0066](0066-one-dot-for-every-listening-mode.md) except how the resting
dash becomes the meter. The companion’s head fades as seven bars spread out
from behind it. The same dot moves to the left for input. Playback keeps one
dot on the right and its halo. The wordmark and installer use the idle face.
Run `just brand` after editing `scripts/brand.swift`.

**Consequences.** The menu bar stays still as Morse changes state. The smaller
symbols beside the face have less room. Check the eyes and the gaps between
the bars at 1× and 2× in light and dark appearances.
