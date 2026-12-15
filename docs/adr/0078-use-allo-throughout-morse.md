---
status: accepted
date: 2026-12-15
deciders: [Savi]
note: "Savi chose Allo throughout Morse after comparing native Mac captures with SF Pro and with Allo on headings alone. All token, shared component, motion and guard rules from ADR 0061 remain binding."
area: [ui, brand, dependencies]
supersedes: [0061]
extends: [0074]
related: [0002, 0028, 0036, 0072]
code: [App/Look.swift, App/Fonts/, App/Info.plist, App/HistoryRow.swift, App/StatusView.swift, App/Control/, Packages/MorseKit/Sources/MorseOverlay/, project.yml, docs/design/system.md, App/LookParts.swift, scripts/guards.sh, scripts/design-literals.txt, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, Packages/MorseKit/Sources/MorseOverlay/MarkStyle.swift, Packages/MorseKit/Sources/MorseOverlay/CanvasTheme.swift]
---

# 78. Use Allo throughout Morse

**Context.** The system typeface was part of [the original design system](0061-one-design-system-tokens-and-shared-parts-in-loo.md).
In a 780 pt window, Allo took two lines for the first sample dictation where
SF Pro took one. Savi chose the same face across the app, including history.

**Decision.** Replace the typeface rule in ADR 0061. Keep its other design
rules and checks. Use [Allo 1.2.5](https://github.com/joshpuckett/allo/releases/tag/v1.2.5)
for Morse’s interface, dictations, controls and on-screen labels. Keep code
and diffs monospaced. System dialogs, symbols and missing glyphs use macOS fonts.

Bundle the original Variable, Regular, Medium, SemiBold and Bold files with their
[license and copyright notices](../../App/Fonts/OFL.txt). Register the Fonts
folder with macOS through `ATSApplicationFontsPath`. No system installation or
font download is needed. SwiftUI styles scale relative to the corresponding
macOS styles. AppKit measures and draws the same faces.

Use the variable file for the intermediate weights and rounder terminals
of the Soft sidebar, headings and panel labels. Keep the static files for
reading and ordinary controls so changing navigation does not reflow dictations.

Use Allo’s single-story a, tailed l, serif I, broken-bar currency, open figures,
round dots and contextual arrows. A typed `->` between words draws as an arrow.
Use equal-width figures for times and counters. Use fraction forms for quantities
in read-only text, leaving dates, paths and progress labels alone. All of this
happens when drawing. The underlying text stays intact for editing, copying and pasting.

**Consequences.** The five font files add 3,113,228 bytes before compression.
Text can wrap earlier. Check narrow layouts when changing labels or type sizes.
Keep the font license with the files in every distribution. Morse’s code stays MIT.
