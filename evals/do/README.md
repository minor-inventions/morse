# Growing the Do it benchmark

Run `just do-coverage` for the scripted development set. It selects Swift
suites from [coverage.json](coverage.json) and checks the names that actually
passed. CI reads the same names from the full run. A missing, skipped or
failing check fails coverage. Parameters count as one method. This is a
regression inventory, not a live task success rate.

The first 24 checks reuse existing fixtures across direct commands, routing,
workflows, interruptions, screen changes and verification. They include
stale targets, wrong shortcuts, compound requests, missing apps, cancelled
input and uncertain writes. Undo remains outside this initial set.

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
