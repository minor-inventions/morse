---
status: accepted
date: 2026-12-15
deciders: [coordinator]
area: [process, performance]
supersedes: []
extends: [0073]
related: [0005, 0055, 0056]
code: [Packages/MorseKit/Sources/MorseCore/Sleeper.swift, Packages/MorseKit/Tests/MorseKitTests/ManualClock.swift, scripts/guards.sh]
---

# 76. App timers take a Sleeper so tests move time by hand

**Context.** Once checks ran on GitHub's 3-core `xcode-27` runner (ADR 0073), tests that
slept and then expected a timer to have fired started failing at random: a mark's linger, a
board's fade, the cleanup backup racing a slow request, the cleanup timeout. The same tests
failed on Savi's Mac under `taskpolicy -b`. Longer sleeps only made them slower and still
flaky. The audit found 76 `Task.sleep` calls in MorseKit's tests, about 25 of which raced an
app timer.

**Decision.** App timers that tests need to drive sleep through `Sleeper` (MorseCore):
`MarkStage`, `BoardStage` and `PageStage` (linger, window checks, page batching), the cleanup
backup timer and its race, `Pipeline`'s cleanup timeout and `Context.ready`'s lookup limit.
Every one defaults to `.real`, which is `Task.sleep` and `ContinuousClock.now`, so the app
runs exactly as before; only tests pass a `ManualClock` and call `advance(by:)`. Tests that
can't use a clock wait for a condition instead. A test that still sleeps says why the clock
can't fail it with `// timing-ok: <why>` (a capped poll, an absence check, a fake's pacing),
and `just guards` refuses an unmarked `Task.sleep` in `Packages/MorseKit/Tests`. Speed
budgets (a model answers in 2 s, matching is quick) carry `.needsRealMac` and run only on
real Macs.

**Consequences.** Timer tests run in milliseconds and give the same answer on any machine.
A new timer that tests need to drive takes a `Sleeper` too. Time the app measures for the
user (the `took` timings) stays on the real clock. Revisit if Swift's standard `Clock`
gains a test clock we can pass in place of `Sleeper`.
