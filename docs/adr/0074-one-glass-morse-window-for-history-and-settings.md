---
status: accepted
date: 2026-12-15
deciders: [Savi]
note: "Savi approved Settings in the main window and chose More glass after comparing both finishes on 2026-12-15."
area: [ui, brand, storage]
supersedes: [0066]
extends: [0061, 0072]
related: [0010, 0013, 0037, 0075, 0077]
code: [App/MainView.swift, App/SettingsView.swift, App/SettingsSidebar.swift, App/SidebarCompanion.swift, App/StatusView.swift, App/Windows.swift, App/LookParts.swift, App/Look.swift, App/WindowGlass.swift, App/HomeView.swift, App/HomeHeader.swift, App/AppModel/AppModel+Keys.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, Packages/MorseKit/Sources/MorseKeys/Action.swift, docs/design/system.md]
---

# 74. One glass Morse window for history and settings

**Context.** A second sidebar and window made changing a model feel like
leaving Morse. Savi wanted the window to share the feel of its floating controls.

**Decision.** Keep the controls and history behavior from
[ADR 0066](0066-one-dot-for-every-listening-mode.md), the companion from
[ADR 0072](0072-morse-uses-the-companion-across-its-icons.md) and the voice cues from
[ADR 0075](0075-the-companion-stays-beside-the-voice-cues.md). Replace the flush
sidebar and opaque main surface inherited from ADR 0062. Give the whole window
a soft desktop tint and set the sidebar and navigation controls on native
Liquid Glass. Older systems use regular material. Reduce Transparency and Increase
Contrast use a solid surface. Keep the mark, navigation order, insets and quiet rows.
Opening Settings by any route uses the same window. Keep history positions across
visits to Settings. Settings changes take effect without a Done button.

Savi chose the Aligned layout and renamed Home to Dictation. Keep the existing
page identifier so the window reopens in the same place. Give Dictation and
Assistant their own switches and shortcut editors. Keep both tabs visible
and their histories readable when off. The saved shortcuts stay in place
while Morse releases the inactive feature’s keys. Dictation defaults to on.
An Assistant paused with its switch keeps the model and account slots, but
its saved mode reads as off in older builds. Recheck the choice on resume.
Selecting a new provider still goes through the usual access review.

Savi chose the Soft sidebar. Keep the upright dot and capsule beside the name.
The eyes follow local hover events inside the active window and smile while
the history row confirms a copy. Leave the head still, skip tracking with
Reduce Motion and leave the menu bar and microphone signals alone.

Move beta enrollment to Updates in Settings. Keep the manual update check in the
menu. Leave destination icons on recent dictations and remove the command icons.

**Consequences.** People can no longer place Settings beside history. They retain
one window size and position. The background adapts to the desktop. No extra screen
permission or picture is involved.
