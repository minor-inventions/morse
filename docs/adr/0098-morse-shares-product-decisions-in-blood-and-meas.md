---
code: [Core, scripts/core.sh, scripts/blood.sh, Packages/MorseKit/Sources/MorseText, App/SettingsSidebar.swift, Omarchy/app]
---

# 98. Morse shares product decisions in Blood and measures performance where people experience it

Two native apps can share a speech engine and still disagree about where Meetings belongs.
Put each common decision in Blood Core once, including navigation, defaults, validation and
reactions to input. Each app supplies its capabilities and binds the result to native controls.
For example, Core orders and labels the sidebar and omits Insights where unavailable. The apps
own rendering, accessibility, permissions, devices, storage and model execution. Before replacing
a rule, compare results, explain intentional differences in the PR and remove the duplicate.
Test the rule in Core and the bindings on each platform. Requiring every helper to match Swift's
speed would keep two implementations even when the difference adds only milliseconds per hour
of audio. Measure at realistic event rates and check the path people experience, including paste
latency, animation responsiveness and dropped audio. Fix meaningful regressions or get explicit
approval for the measured trade-off.

Swift already ran on Linux. We chose Blood for a small library both apps can use, with a narrow
C interface for Swift. Blood is pre-alpha and its ownership checker has gaps. Pin the compiler
and its checksum, retest Core on upgrades and keep files, network and permissions outside Core.
If a text transformation fails, preserve the original. If Blood stalls, the C interface lets us
replace the implementation without changing the Mac app.
