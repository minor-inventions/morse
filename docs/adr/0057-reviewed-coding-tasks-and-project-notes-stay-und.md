---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [ui, pipeline, privacy, storage, network]
supersedes: []
extends: [0013, 0038, 0043, 0054]
related: [0055, 0056]
code: [Packages/MorseKit/Sources/MorseModels/ClaudeCode.swift, Packages/MorseKit/Sources/MorseModels/CodingRequest.swift, Packages/MorseKit/Sources/MorseModels/ProjectCheck.swift, Packages/MorseKit/Sources/MorseCore/CodingProposal.swift, Packages/MorseKit/Sources/MorseCore/ProjectNotes.swift, Packages/MorseKit/Sources/MorseCore/TestReport.swift, App/Coding/, App/HomeView.swift]
---

# 57. Reviewed coding tasks and project notes stay under your control

**Context.** A developer wants to go from a spoken explanation to a tested change without
repeating the problem. Spoken Ask gives Claude Code no tools, project or screen. That
boundary still applies to every ordinary question.

**Decision.** A coding task starts with a review of the exact brief and chosen files.
Only the user can send it. Use the installed Claude Code account with tools disabled to
propose changes to the selected text. The user sees the proposed changes before applying
them locally. Reject stale files. Show the test command and require a separate user action
to run project code. Only a completed local check can establish a test result. Never run
a command from an answer.

One source file and up to three read-only examples or tests can accompany the brief
and notes, limited to 128 KB in total. Use the same isolated CLI launch as spoken Ask.
Escape file mentions inside JSON. Validate exact non-overlapping replacements in the
chosen file. Recheck the reviewed bytes before sending, applying, testing and undoing.
Test failures link only to files already selected. The local voice can read counts
and numeric comparisons when requested. Adding diagnostics to the editable brief
is separate from sending it.

Remember only notes the user chooses to save, up to 8 KB per pair. The personal
field applies to any project and the other is keyed by the resolved folder path.
Store them in the owner-only `Morse/coding-notes.json` under Application Support.
They survive history clearing until edited or forgotten in a review. Never attach
the absolute project path or silently infer preferences from past questions.

**Consequences.** The service can charge the user's account for a task. Neither audio nor
a screenshot is attached. A proposed patch and test output stay out of logs and history.
Tests run with the user's permissions and can change files or contact services, so
choose trusted projects. The action allowlist for assistant tools remains unchanged.
