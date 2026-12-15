---
status: superseded
superseded-by: [0072]
date: 2026-12-15
deciders: [Savi]
area: [ui, brand]
supersedes: [0011]
extends: [0061, 0066]
related: [0069]
code: [App/Mark.swift, App/Look.swift, App/AppIcon.icon, App/Assets.xcassets, scripts/brand.swift, docs/brand/]
---

# 70. The Morse app icon uses the Control companion

**Context.** The companion gives the dash two eyes. Savi chose it for the app
icon, in ink on warm paper, with its head level. The menu bar still needs to
show what Morse is doing at a glance.

**Decision.** Use the companion at rest for the app icon. Cut the eyes through
the dash so they pick up the background. Use a light face in dark and tinted
appearances. Let macOS supply the glass and the mask.

Keep the rest of [ADR 0011](0011-visual-language.md) as updated by ADRs 0061
and 0066. The menu bar keeps its four dot-and-dash shapes at a fixed width.
The wordmark stays the same. Edit `scripts/brand.swift` and run `just brand`
to regenerate the assets.

**Consequences.** People can recognise the companion in Finder before they
start Control. The static drawing and the moving companion live separately.
When the face changes, check them together and look at the 16 px icon first.
