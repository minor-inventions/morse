# Scoreboard

One row per release, so a release that got slower or less accurate is caught before
testers feel it. `just scoreboard --live --cleanup --version <version>` prints the next two
rows and fails if any number is over its budget in [`budgets.json`](budgets.json). The
release skill runs it before every build (`.agents/skills/release`, step 2).

All numbers come from one Mac: Savi's Mac mini (M4 Pro, 24 GB, macOS 26.6), on the Release
build for the live numbers, with nothing else dictating. Rows from another Mac aren't comparable; say so in the row if it happens.

## Speed

| Version | Date | Commit | Release → paste, skip path (median / p95 ms) | Release → paste, cleanup path (median / p95 ms) | Cold start (ms) | Model open (ms) | Memory idle / dictating (MB) | Idle CPU (%) | Idle energy (mW) | Idle wakeups (/s) |
|---|---|---|---|---|---|---|---|---|---|---|
| 0.3.4 | 2026-12-08 | `6b1d767` | pending live run | pending live run | pending live run | 372 | pending live run | pending live run | pending live run | pending live run |

## Accuracy

| Version | WER synthetic | WER holdout | Code-word prompts wrong (synthetic / holdout) | WER prose | Gate missed | Cleanup model | Cleanup vs clean text (before → after) | Meaning guard threw out | Cleanup model time (median / p95 ms) |
|---|---|---|---|---|---|---|---|---|---|
| 0.3.4 | 26.4% | 28.5% | 20 of 30 / 17 of 20 | 3.8% | 1 | pending live run | pending live run | pending live run | pending live run |

0.3.4's rows were measured at `6b1d767`, seven commits after the tag. None of those commits
changed the pipeline (`git diff v0.3.4 6b1d767 -- Packages/MorseKit/Sources` touches only
the history list rule and the download pill); the app changes are a file split and a key
binding fix.

## What each number is

**Release → paste** is `just live-test-release`: Morse plays a `say` recording in place
of the mic while a script holds Left ⌥, lets go 20 ms after the last word, and times key
release to the text appearing in TextEdit. 20 runs per path. The skip path is plain
sentences the cleanup gate passes through untouched; the cleanup path is two sentences with
a repeat or a correction in them, which go to the model picked in Settings. The trace
(ADR 0006) has the same span from inside the app. p95 of 20 runs is the 19th fastest.

**Cold start** is from the process starting to Morse logging "ready to dictate", with the
model already downloaded. **Model open** is opening Parakeet from disk inside `just eval`.
The first launch after install also downloads about 400 MB and has macOS compile the model;
that happens once and isn't on the board.

**Memory** is the footprint Activity Monitor shows, read from the kernel
(`proc_pid_rusage`): idle is after the dictations and a minute's rest, dictating is the most
it reached during the live test. **Idle** is those 60 seconds of Morse doing nothing: CPU
time over wall time, energy from the kernel's per-process count, and idle wakeups (the
number Activity Monitor shows).

**WER** (word error rate) is the share of words wrong, missing or extra against the
expected text, after Morse's word list and text rules, the way `just eval` scores it.
Synthetic is 30 coding prompts, holdout 20 coding prompts no word list was written for,
prose 15 everyday sentences. A code-word prompt is wrong if any of its code words
(`useEffect`, `AppModel.swift`) isn't spelled exactly. All of them are `say` voices. Parakeet's own time per clip is checked too (`transcribeP95Ms` in the
budgets). `just speech-bench` measures the same thing but is for comparing engines, so the
board uses `just eval`, which runs the pipeline the app runs.

**Gate missed** is messy dictations in `evals/cleanup.json` that the gate let through
without cleanup and that were still messy as heard.

**Cleanup** sends the cleanup set through the model in Settings, as the app would. "Before
→ after" is word accuracy against the clean text on the prompts that went to the model.
Cleanup model time counts only replies that were pasted, so a slow reply the guard then
threw out isn't in it. "Meaning guard threw out" is replies `MeaningGuard` rejected because they changed a number
or a "not"; the user then gets the uncleaned text. With about 13 prompts sent per run, one
rejection is 8%, so read it as a count.

## Budgets

The limits are in [`budgets.json`](budgets.json), each with its reason. The speed limits
come from the spec (#3, #12): text within 0.3 s, cleaned text within 1.5 s. Accuracy limits
are 0.3.4's numbers plus one point of WER, and no more code-word prompts wrong. A budget
changes in its own PR that says why, never in the release PR that would have failed it.

## What the eval set can't tell us yet

Every clip is a `say` voice reading a script. That's fine for catching a regression from one
release to the next, but it isn't how Savi talks, and it says nothing about a real mic or a
room. The numbers that matter most for testers need his voice:

1. **Record the 30 synthetic prompts** with `just record-evals` (about 15 minutes, issue
   #12). Then `just eval --mine` gives WER and code words on his voice and mic.
2. **Ten messy dictations of his own**, said the way he'd really say them: two with "um" or
   "uh", two with a repeated word, three corrections ("Tuesday, no, Wednesday"), and three
   with numbers or a "don't" in them, because those are what the meaning guard watches.
   Today the cleanup set's messy prompts are scripted, and Parakeet drops most of `say`'s
   "um"s, so the gate and the guard are only lightly tested. `just record-evals` reads
   its prompts from a set file, so these need a small one (`evals/mine-messy.json`) first.
3. **Five long ones**, 20 to 40 seconds each, since every clip on the board is under 7 s.

The clips stay in Application Support under the record-evals rules and never go in the
repo. Once they exist, the scoreboard should get a "his voice" column.
