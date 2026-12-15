---
status: superseded
superseded-by: [0064]
date: 2026-12-14
deciders: [Savi]
note: "Savi chose to remove search and approved the wordmark below the controls and full-halo speaking glass on 2026-12-14."
area: [ui, brand]
supersedes: [0062]
extends: [0031, 0061]
related: [0011, 0013]
code: [App/PillView.swift, App/PillSurface.swift, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, App/Look.swift, App/LookParts.swift, App/MainView.swift, App/SettingsView.swift, App/SettingsSidebar.swift, App/HomeView.swift, App/HomeWeek.swift, Packages/MorseKit/Sources/MorseOverlay/CanvasTheme.swift]
---

# 63. A quieter history window and a distinct speaking pill

**Context.** At minimum width the search field covered page controls. The Morse
name competed with the window buttons. Waiting and speaking showed the same dots.

**Decision.** Keep the flush sidebar, paper and ink, 52 pt title row, type roles,
compact headings and weekly inspector from [ADR 0062](0062-one-window-surface-a-flush-sidebar-an-integrated.md).
Place the Morse mark and name on their own line below the window buttons. Label
Settings. Use 34 pt navigation rows and the same leading inset for titles and content.
Home and Assistant have no text search or Find command. Home shows the active
app filter. All apps clears it. Assistant copies the answer by default when one
exists and offers Copy question separately.

Keep the single capsule and interruptible transitions of ADR 0031. Dots mean
waiting. While speaking, show a speaker, the word Speaking and Esc to stop on
glass with a soft halo around the full perimeter. The solid accessibility
fallback keeps the shape and text without the halo.

**Consequences.** Finding an older phrase takes browsing. The brand uses another
line of vertical space. The pill distinguishes speech from waiting even without
color. Retention, clipboard protections and permissions stay the same.
