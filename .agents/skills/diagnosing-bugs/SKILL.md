---
name: diagnosing-bugs
description: Find and fix a Morse bug by reproducing it first, then fixing it with a regression test. Use when something is broken, crashes, pastes the wrong text, loses permissions, or got slower, or when someone says "debug" or "diagnose".
---

# Diagnosing bugs

Reproduce first. No theory until you have one command that shows the bug.

## 1. Build a loop that goes red

Find the fastest way to see the bug happen, in roughly this order:

1. A failing Swift Testing test in `Packages/MorseKit` (`just test`).
2. A small fixture: a short audio file or a captured transcript run through the pipeline.
3. The running app (`run-morse`): launch, trigger, read `just logs`, take a screenshot.
4. Compare two versions: the last good commit against now (`git bisect run` with the loop).
5. Last resort, Savi does it: give him numbered steps, one at a time, and ask what he saw.

Then tighten it: faster, sharper (checks the exact symptom, not "didn't crash"), the same
result every run. For a flaky bug, run it 50 times and raise the failure rate before
anything else.

Done when you can name one command you've already run that fails on this bug. If you can't
build one, stop and tell Savi what you tried and what you need (a log, a screen recording,
his machine's macOS version).

**Permissions bugs:** if Microphone or Accessibility grants vanished, check signing before
anything else (`codesign -dv --verbose=4` on the built app; see `run-morse`).

## 2. Reproduce and shrink

Confirm it's the bug Savi described, not a neighbor. Then cut inputs and steps one at a time
until every remaining piece is needed to make it fail.

## 3. Hypotheses

Write 3 to 5 ranked guesses, each with a prediction: "If X is the cause, changing Y makes it
go away." Share the list with Savi in plain words; he may know what changed recently. Don't
wait if he's away.

## 4. Probe

One change at a time, each tied to a hypothesis. Prefer the debugger or a targeted log. Tag
temporary logs with a unique prefix (`[DEBUG-a4f2]`) so they're easy to remove. Never log
audio contents or pasted text beyond what the bug needs; it's the user's speech.

Slowness: measure first (key release to text pasted, with `os_signpost` or timestamps in the
log), then bisect. No fix without a before and after number.

## 5. Fix with a regression test

Turn the shrunk repro into a failing test at a seam that really exercises the bug. Watch it
fail, fix, watch it pass, then rerun the original loop. If no honest seam exists, say so in
the PR; that's a finding.

## 6. Clean up

- [ ] Original repro no longer fails
- [ ] Regression test passes (or the missing seam is noted)
- [ ] No `[DEBUG-` lines left (`grep -r "\[DEBUG-"`)
- [ ] `just check` passes
- [ ] The PR says what the cause was, in one plain sentence
