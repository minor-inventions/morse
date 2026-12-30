---
code: [Core, scripts/core.sh, scripts/blood.sh, Packages/MorseKit/Sources/MorseText]
---

# 96. The parts of Morse every platform shares are written in Blood

Morse is getting a Linux version, Omarchy first. A second app that repeats how dictation spells,
formats and decides would drift from the first, so those parts move, piece by piece, into one core
in Blood (`Core/`) that each platform's app links through a C interface. The Mac app stays in
Swift, as do the interface, Accessibility, screen capture and Apple's models: they're different on
each platform whatever the language. A piece moves only when it gives the same answers as the
Swift it replaces (or a difference is found, judged and written in the PR), isn't slower, and the
Swift is deleted in the same change, so there's never a second copy to keep in step. `MorseText`
went first.

The surprise is the choice of compiler. Blood is pre-alpha, breaks compatibility between releases
that come out daily, and says its ownership checker has gaps. Swift on Linux was the safer option:
`MorseText` already compiled there. Blood was picked for one small library to link from any
platform, its cross-platform UI and its speed. What contains the risk: the compiler is pinned to a
version and checksum and moves only in a PR that tests the core again; the core gets text and
returns text, with no files, network or permissions; and a call that fails leaves what was said as
it was. If Blood stalls, the C interface is the line to rewrite behind.
