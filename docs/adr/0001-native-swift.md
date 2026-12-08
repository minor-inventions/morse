---
status: accepted
date: 2026-11-23
deciders: [Savi]
area: [platform, dependencies]
code: [project.yml, Packages/MorseKit/Package.swift]
---

# 1. Native Swift, not Tauri/Rust

Date: 2026-11-23. Status: accepted.

**Context.** The first version was Tauri and Rust with whisper.cpp. The vision needs the
fastest local speech models, overlays that float over every app, Accessibility and screen
capture. The fastest local model on a Mac (Parakeet on the Neural Engine via FluidAudio) is
Swift-only, and the rest are Swift-first Apple APIs.

**Decision.** Rewrite as a native Swift app: a thin SwiftUI app over a Swift package
(`MorseKit`) split into testable targets. XcodeGen generates the Xcode project.

**Consequences.** Faster transcription (about 0.2s against 1s per sentence), direct access to
macOS APIs, no Windows version without a second app. The Rust version is in git history
before this change.
