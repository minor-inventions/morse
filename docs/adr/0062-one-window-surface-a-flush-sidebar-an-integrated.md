---
status: superseded
superseded-by: [0063]
date: 2026-12-14
deciders: [Savi]
note: "Savi picked option B (near-neutral paper) from the two surfaces drawn in the design-system artifact on 2026-12-14 and asked for the migration."
area: [ui, brand]
supersedes: [0007]
extends: [0061]
related: [0011]
code: [App/Look.swift, App/LookParts.swift, App/MainView.swift, App/SettingsView.swift, App/SettingsSidebar.swift, App/HomeView.swift, App/HomeWeek.swift, Packages/MorseKit/Sources/MorseOverlay/CanvasTheme.swift]
---

# 62. One window surface: a flush sidebar, an integrated title row and near-neutral paper

**Context.** After ADR 0061 the windows still used `NavigationSplitView`, which on macOS 26
draws the sidebar as a floating, rounded glass panel inset from the window edge. Savi said
the sidebar looked "almost like a rectangle" and Home's surface was "a strange color": the
page was the system's text background with warm paper (`#FBF9F4`) laid over it at 40%, and
the glass sidebar beside it was a third color. He pointed at
T3 Code and the Claude desktop app and asked for their principles, not their look: one
flush, full-height sidebar behind a hairline, neutral surfaces, the title in the window's
top row, compact section labels, and color only for meaning. Two surfaces were drawn in the
design-system artifact: A, plain system white and gray; B, near-neutral paper with a trace
of Morse's warmth. Savi picked B.

**Decision.**

- **Paper and ink, option B.** Page `#FBFAF8` light, `#1F1E1C` dark; ink `#21201E` and
  `#F2F1EE`; secondary text `#6C6964` and `#A6A39D`. Measured on the page: text 15.6:1 and
  14.7:1, secondary 5.2:1 and 6.6:1, secondary on a selected row 4.63:1 and 5.17:1. Rules are
  ink at 10%; hover and selected fills are ink at 4.5%/6.5% light and 6%/9% dark, with
  stronger Increase Contrast values. `CanvasTheme` copies the same paper and ink.
- **One flat window.** Both windows are `SidebarLayout` (`App/LookParts.swift`): a 200 pt
  sidebar on the page's own color, a vertical hairline, then the page. No split view, no
  floating sidebar, no second surface color behind the page.
- **An integrated title row.** The top 52 pt row holds the traffic lights, the app's name
  over the sidebar (with the mark in the main window) and the page's name over the page, in
  `Look.barTitle`. Pages no longer draw their own big title. A page with controls (Home,
  Assistant) draws a `PageBar`: its name, then its controls as quiet icons; search stays in
  the window toolbar at the trailing edge.
- **Compact section labels.** Day groups and similar headers are `SectionLabel`: small,
  medium-weight secondary text followed by a hairline.
- **An inspector, not a column.** Home's last-7-days summary is a 240 pt right panel behind
  a hairline, shown when the history keeps at least 480 pt.
- **Type roles move down a step.** `hero` is now only Setup's heading; Home's top line and
  its numbers use `display`.

This extends ADR 0061 (its roles, spacing and check stay) and replaces its paper and ink
values. The menu bar mark and the app icon keep ADR 0011's warm ink and paper.

It supersedes ADR 0007, whose sidebar and title bar were the system's. The rest of 0007
holds: the window, controls, menus, SF Symbols and materials stay native and UI text stays
SF Pro, so Bold Text and larger sizes keep working; the brand lives in content, with one
display line per screen, one accent with one job and the dot-dash mark.

**Consequences.** Morse looks like it belongs on the Mac next to Finder, Claude and T3
Code, and both windows share one layout component instead of two split views. The cost:
the sidebar no longer collapses (no split view), and the page's title row is drawn by
Morse, so a future toolbar item has to be checked against it in snapshots. Settings and
Dictionary still draw native grouped forms with rounded boxes; moving them to hairline rows
is the next step and needs no new decision. Revisit if a later macOS makes the flush
sidebar look foreign, or if Savi wants a collapsible sidebar.
