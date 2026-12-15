---
status: superseded
superseded-by: [0062]
date: 2026-11-24
deciders: [Savi]
area: [ui, brand]
code: [App/Look.swift, App/HomeView.swift, App/SetupView.swift]
---

# 7. Native chrome, Morse's own look in the content

Date: 2026-11-24. Status: accepted.

**Context.** Morse's design rules said "no brand colors": system controls, system colors and
SF Pro only, so Morse would look like it came with the Mac. Once the audience widened to
anyone, not only developers, Morse needs a window people open on purpose: a first-launch
setup and a home for recent dictations (concept loop, board "Morse UI concept loop",
pages 7–9). Drawn in the plain system look, it read as unfinished. Polished in a hurry, it
read as AI-made: Inter, a centered column, bordered cards, green checks. Savi admires how
Granola and Wispr Flow feel, and both keep a calm, distinct look without breaking how a
Mac app behaves.

**Decision.** Chrome stays native: the window, title bar, sidebar, controls, menus,
SF Symbols and materials are the system's. The brand lives in content: one display line
per screen, warm tinted neutrals, one accent with one job, and the dot-dash mark. Each
design round fixes these values in a token plan before drawing, with Granola as the primary
reference, and checks its frames against a list of AI-made defaults
(`.agents/skills/concept-loop/references/taste.md`).

**Consequences.** Morse gets a recognisable look that has to be kept consistent: values come
from the token plan, not from each screen. Light and dark both need their own tinted values.
Any display typeface we ship must be open-licensed and bundled; UI text stays SF Pro, so
accessibility settings (Bold Text, larger sizes) keep working. The menu bar mark stays
monochrome.
