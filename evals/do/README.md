# Growing the Do it benchmark

Run `just do-coverage` for the scripted development set. It selects Swift
suites from [coverage.json](coverage.json) and checks the names that actually
passed. CI reads the same names from the full run. A missing, skipped or
failing check fails coverage. Parameters count as one method. This is a
regression inventory, not a live task success rate.

The first 24 checks reuse existing fixtures across direct commands, routing,
workflows, interruptions, screen changes and verification. They include
stale targets, wrong shortcuts, compound requests, missing apps, cancelled
input and uncertain writes. The undo experiment adds seven checks below.

For each new behavior, add a positive case and a plausible wrong outcome.
Include a focus change or stop when the action can race user input. Register
new Swift methods once under the primary challenge. Check planner and action
counts alongside the result. Never count a paraphrase as a new capability.

For observable desktop changes, also add a disposable [suite task](suite.json)
with a grader independent of the assistant. Check both the intended effect
and other state that must stay unchanged. Run `just do-suite-check` for
page solutions, then the [live suite](../../docs/development.md) on a free
Mac. Keep held-out apps separate. Record attempts, failures, unwanted effects
and successful timings by input method. Never commit real user content.

## Undo under interference

Run `just test --filter CheckboxUndoTests` to exercise an offscreen AppKit
checkbox in the test process. No desktop keys, planner, screen capture or
persistent state are involved. Compare the actual checkbox value and number
of writes with the result reported by the test session.

The fixture owns the revision counter and can compare it and write in one
operation. A pair of user toggles leaves the value unchanged but advances
the revision. Even if those toggles happen after the initial undo check, the
write must be refused. Lost or conflicting evidence after the inverse gives
an unknown result and consumes the attempt.

Keep this experiment in the test target. To extend it to an app, first
demonstrate stable identity, a trustworthy revision covering every edit and
an atomic conditional write. A checkbox value alone cannot establish these
conditions. This adds no general undo command to Morse.
