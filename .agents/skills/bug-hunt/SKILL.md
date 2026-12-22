---
name: bug-hunt
disable-model-invocation: true
description: Find and fix Morse interaction bugs before users report them. Exercise changed behavior, follow up on a suspicious trace, or run a focused desktop bug hunt. For release compatibility use qa.
---

# Hunt for one reproducible Morse bug

Start from the requested area. Otherwise inspect the latest changes (`git log -10 --oneline -- App Packages/MorseKit`) and choose a user action whose outcome has little coverage. Read the guide, action handler and nearest test. Write down what a user should observe before running anything. Don't assume an unfamiliar choice is a bug.

## Get a baseline

Check `just --show hunt` first. On older branches without that recipe, use the focused tests available there. If a sibling worktree has the runner, use its offline inspection mode for compatible artifacts. A live run in a different checkout tests that checkout only.

- On a free local desktop, run `just hunt windows --json` for the menu, navigation and Settings, or `just hunt composer --json` for the pill, dictation recovery and chat. `just hunt` runs both. These can take focus. Leave a running Dev app and other sessions alone.
- Else use `just hunt windows --inspect FOLDER --json` or the composer equivalent on an existing suite folder. A blocked run, an old fixture missing a new assertion, a failed build or a missing screenshot isn't evidence of a product bug. Continue with focused MorseKit tests, saved synthetic evidence or code inspection.
- For reported incidents use morse-debug when available. For non-UI bugs prefer the smallest deterministic Swift test with synthetic data. Never inspect real dictations, post global keystrokes, send provider requests or change permissions to hunt for bugs.

## Try something the existing tests don't

Pick one sequence and vary one condition at a time. Use the real handler, not a copy of its logic. Add a narrow probe to the relevant debug snapshot or Swift suite.

- Complete an action twice. Close and reopen. Look for stale selection, overlays, duplicated work or lost focus.
- Compare click, shortcut and Return. Use two distinguishable rows and select the older one. Check both the side effect and the state left on screen.
- Start, cancel, immediately retry, then deliver the old completion. Count writes and confirm the new operation survives.
- Try empty, one item, last item, wrapping text, then short text. Check keyboard focus, reachability, clipping and disabled actions.
- Make a dependency fail with a stub. Verify recovery preserves user input and doesn't claim success. Keep clipboard tests on a private pasteboard.

Inspect the relevant frames even when checks pass. Prioritize data loss, unintended actions and privacy first, then broken flows and small visual defects. Investigate timing failures without blindly retrying until green.

## Fix and retain evidence

Reproduce on the unchanged behavior with the new test. Record expected versus actual and the shortest steps. When asked to fix, change the responsible code and rerun the same sequence plus a neighbor. Keep the regression test. If a product decision is ambiguous, describe the trade-off instead of guessing. Update docs affected by the change.

Report the tested commit, scenario, observable failure, before/after result, evidence paths and what remained untested. Keep raw artifacts local. If no defect reproduced, report the exercised cases and one next gap. Don't file issues, push or ship unless requested.
