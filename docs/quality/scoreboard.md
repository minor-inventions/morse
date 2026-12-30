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
| 0.3.6+ Cohere Nano | 2026-12-08 | `719e0fe`+ | not run | not run | not run | 962 | not run | not run | not run | not run |
| 0.3.6+ Parakeet, same branch | 2026-12-08 | `719e0fe`+ | not run | not run | not run | 638 | not run | not run | not run | not run |
| 0.3.5 | 2026-12-08 | `efa8859` | 220 / 254 | not measured (secure input was on) | 642 | 547 | 55 / 58 | 0.21 | 0.1 | 0 |
| 0.3.4 | 2026-12-08 | `6b1d767` | pending live run | pending live run | pending live run | 372 | pending live run | pending live run | pending live run | pending live run |

## Accuracy

Pairs are synthetic / holdout.

| Version | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose | Misheard, names around | WER prose, names around | Fast file names wrong, names around | Gate missed | Cleanup model | Cleanup vs clean text (before → after) | Meaning guard threw out | Cleanup model time (median / p95 ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0.4.1+ Parakeet Unified (M1 Pro) | 10.6 / 17.2 | 3.1 / 4.7 | 9 / 7 | 5 / 8 | 12 of 30 / 12 of 20 | 1.9% | 6 / 7 | 1.9% | 5 of 14 | 2 | not run | not run | not run | not run |
| 0.4.1+ Parakeet Clean (M1 Pro) | 15.7 / 21.0 | 4.3 / 5.4 | 10 / 6 | 7 / 10 | 16 of 30 / 13 of 20 | 3.2% | 7 / 8 | 3.2% | 2 of 14 | 1 | not run | not run | not run | not run |
| 0.4.1-beta.674 Parakeet Clean | 13.9 / 20.4 | 3.1 / 5.4 | 8 / 5 | 7 / 10 | 14 of 30 / 13 of 20 | 3.8% | 6 / 8 | 3.8% | 5 of 14 | 1 | not run | not run | not run | not run |
| 0.3.6+ Parakeet Ultra (trial) | 12.0 / 13.4 | 1.8 / 3.1 | 13 / 8 | 4 / 6 | 15 of 30 / 12 of 20 | 1.9% | 3 / 6 | 1.9% | 2 of 14 | 1 | not run | not run | not run | not run |
| 0.3.6+ Parakeet, Ultra's branch | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8% | 5 / 8 | 3.8% | 3 of 14 | 1 | not run | not run | not run | not run |
| 0.3.6+ Cohere Nano | 11.1 / 16.1 | 4.3 / 4.7 | 10 / 9 | 3 / 5 | 12 of 30 / 11 of 20 | 1.9% | 3 / 4 | 1.9% | 4 of 14 | 2 | not run | not run | not run | not run |
| 0.3.6+ Parakeet, same branch | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8% | 5 / 8 | 3.8% | 3 of 14 | 1 | not run | not run | not run | not run |
| 0.3.6+ fast file names | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8% | 5 / 8 | 3.8% | 3 of 14 | 1 | not run | not run | not run | not run |
| 0.3.6+ near misses | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8% | 5 / 8 | 3.8% | not run | 1 | not run | not run | not run | not run |
| 0.3.6+ code words | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8% | not run | not run | not run | 1 | not run | not run | not run | not run |
| 0.3.5 | 26.4 / 28.5 | 3.7 / 5.4 | 17 / 10 | 6 / 10 | 20 of 30 / 17 of 20 | 3.8% | not run | not run | not run | 1 | not run | not run | not run | not run |
| 0.3.4 | 26.4 / 28.5 | 3.7 / 5.4 | 17 / 10 | 6 / 10 | 20 of 30 / 17 of 20 | 3.8% | not run | not run | not run | 1 | pending live run | pending live run | pending live run | pending live run |

The two M1 Pro rows are the branch that makes Parakeet Unified the default, on top of `b992ba8c`, on
2026-12-30. They come from a MacBook Pro (32 GB, macOS 27.2) with the sets `just scoreboard` runs, so
compare them with each other and not with the rows below. Unified is over three budgets: fast file names
(5 of 14, limit 3), gate missed (2, limit 1) and misheard with names around (6, limit 5). Clean is over
the last one too on that Mac (7). Four of the five fast file names stay wrong with the word list off.

Clean runs on the Neural Engine and Unified on the graphics chip, so other work on that chip slows only
Unified. Median time for a clip of about 2.5 s, and for one of 102 s, the two models taking turns while
a test program kept the chip busy for part of every 16.7 ms frame. Where there are two numbers, the
second is from a run with other work on the Mac too:

| Added graphics work | Clean | Unified | Clean, 102 s | Unified, 102 s |
|---|---|---|---|---|
| None | 77 ms | 73 ms | 0.66 s | 1.9 s |
| 8 ms a frame | 90 / 122 ms | 107 / 217 ms | 0.66 s | 2.7 s |
| 13 ms a frame | 94 / 108 ms | 205 / 306 ms | 0.68 s | 4.4 s |
| All of it | 179 ms | 1273 ms | not run | not run |

A silent run when the key goes down, to warm Unified up, didn't fix this: 205 ms with or without it at
13 ms a frame, and 1218 against 1273 ms with the chip full. After a 10 s pause Unified took 92 ms, and
91 with the silent run.

On 2026-12-30, `just scoreboard --version 0.4.1-beta.674` at `1c01a5cd` on
macOS 26.6.2 exceeded three limits. Parakeet Clean misheard 7 synthetic code
terms (limit 6) and 6 with project names (limit 5). It missed 5 fast filename
prompts (limit 3). See [#668](https://github.com/minor-inventions/morse/issues/668).
The [short paste test](../qa/compat-matrix.md#matrix) is separate from a full
release speed run with cleanup.

On the same Mac, the #668 fix on top of `4fe312ec` passed all 18 budgets
measured by `just scoreboard`. Synthetic code terms misheard fell from 7 to 6
and from 6 to 5 with project names. Fast filename misses fell from 5 to 2
of 14. Holdout misses stayed at 10 without names and 8 with names, and prose
word error stayed at 3.8% both ways. This was a development check without
the live or optional cleanup runs.

The two Ultra rows are the branch that adds Parakeet Ultra as an English trial,
on `7250e90`, with `just scoreboard --model parakeet-ultra` and `just scoreboard`; model open
599 against 682 ms. Parakeet Clean's row is unchanged. Ultra hears better (WER, misheard code
words, prose, fast names) but writes more heard-right code words wrong (13 / 8 against 9 / 5):
it glues or hyphenates what Parakeet writes as separate words ("appmodel.swift", "npm
rundev"), which Morse's code-word rules were built on. So it stays an option, not the default.

The two "0.3.6+ … same branch" rows are the branch that adds Cohere Nano as a second
speech model, on top of `719e0fe`, with `just scoreboard` and `just scoreboard
--model cohere-nano`. Parakeet's numbers are the same as the row below it, so the new
stages (Nano's style rules, run-together names in the word list) changed nothing for it.
Nano mishears about half as many code words (3 / 5 against 6 / 10) and gets prose closer
to what was said (1.9% against 3.8%), but its plain-English WER inside coding prompts is a
point higher on the synthetic set (4.3% against 3.1%). Three Nano budgets differ from
Parakeet's, each with its reason in `budgets.json`: model open (it checks 565 MB of hashes
and warms up), fast file names (4 of 14) and gate missed (2).

The "0.3.6+ fast file names" row is the branch that matches a blurred "dot swift" and
reads the Claude app's Code-tab project, measured with `just scoreboard` on top of
`3121cda`. Its new column runs `evals/fast.json`: 14 file names from this repo said by `say -r
300`, with the repo's names around. With the new step switched off, 6 of 14 were wrong; with
it, 3. Every other number matches the row below.

The "0.3.6+ near misses" row is the branch that matches misheard code words to real names,
at `bbf1f84`, with `just scoreboard`. It adds two columns that run the sets with
names around, as in real use: the synthetic set with this repo's names (`--project .`), the
holdout with a web project's terminal screen (`--nearby evals/screens/web-project.txt`), and
the prose set with this repo's names. The before, with `--no-near-misses` on the same
branch: 5 / 9 misheard and 3.8% prose. Without names nothing can change, so the old columns
match the row below. Text stages took at most 0.95 ms per clip.

The "0.3.6+ code words" row is the branch that added the code-words stage, at
`40f9e18`, measured with `just scoreboard` (no `--live`, no `--cleanup`; the stage doesn't
touch either). The eval sets run on main (`adba999`) gave 0.3.5's numbers exactly, so
that row is the before. Written wrong fell 17 → 9 and 10 → 5; misheard didn't move, since
that's the speech model. The prose set comes through the same as before, run as a terminal
and as a chat app (`--place chat`). The eval sets have no
screen, so the names-near-the-cursor half isn't in these numbers: with three source files
standing in for the screen (`just eval --nearby`), synthetic goes from 10 to 20 of 30
prompts right, against 15 with the names alone and 16 with the rules alone.

0.3.5's cleanup path wasn't measured. All 40 dictations in the live run pasted (20 of 20
endings kept on each path), but none went to the cleanup model: Google Chrome had secure
input on (a focused password field), and Morse never sends text to cleanup while it is
(#77). The live test now stops before it starts if secure input is on. The cleanup columns
of the accuracy row need `--cleanup`, which that run didn't pass. Its accuracy matches
0.3.4 word for word, as expected: nothing in the pipeline changed.

0.3.4's rows were measured after the tag: the accuracy row at `6b1d767`, seven commits
later, and its split columns at `d123ead`, which gives the same WER. None of those commits
changed the pipeline (`git diff v0.3.4 d123ead -- Packages/MorseKit/Sources` touches only the
history list rule, the download pill and the scoreboard's own eval output); the app changes
are a file split, a key binding fix and one log line.

## Running it

`just scoreboard --live --cleanup --version <version>` needs the Mac to itself for about
six minutes, downloaded Morse already closed, cleanup on in Settings, and no password
field focused in any app. If Morse is running, the live scoreboard stops before any eval.
Like `just live-test-release`, the scoreboard leaves the test build running. It never
reopens a previous Dev build, which could quit Morse.

Up to 0.3.5, Morse sent nothing to cleanup while macOS secure input was on anywhere. Now it
skips cleanup only when the app it pastes into holds it, or when it can't tell who does. To
keep the cleanup path honest, the live test still stops before it starts if secure input
is on, and names the app holding it.

The cleanup key is read the way the app reads it. `just eval --cleanup` takes
`MORSE_CLEANUP_KEY` from the environment, or else the Keychain. The live test's build reads
the Keychain like the installed app; if macOS asks whether Morse may use the key, choose
Always Allow. In 0.3.5's run Morse read the key for every dictation (it does whenever
cleanup is on) and none waited on a prompt, but secure input then kept cleanup from
running, so whether the key worked is still unknown. Handing the test build a key any
other way (a file, the environment) would break the rule that the key lives in the
Keychain, never in a file, so it would change a promise in `docs/guide.md` first.

## What each number is

**Release → paste** is `just live-test-release`: Morse plays a `say` recording in place
of the mic while a script holds Left ⌥, lets go 20 ms after the last word, and times key
release to the text appearing in TextEdit. 20 runs per path. The skip path is plain
sentences the cleanup gate passes through untouched; the cleanup path is five sentences
with a false start or a filler in them, which go to the model picked in Settings. The trace
has the same span from inside the app. p95 of 20 runs is the 19th fastest.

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
(`useEffect`, `AppModel.swift`) isn't spelled exactly. All of them are `say` voices.
Parakeet's own time per clip is checked too (`transcribeP95Ms` in the budgets). `just speech-bench` measures the same thing but is for comparing engines, so the
board uses `just eval`, which runs the pipeline the app runs.

**WER outside code words** scores only the ordinary English in the coding prompts, which
is the speech model's hearing. A **code word written wrong** came out with every letter
right but the spaces, dots or capitals off ("app model.swift" for `AppModel.swift`, "audio
dot loudness"); the word list and rules own those. A **misheard** code word has different
letters ("parapet speech" for `ParakeetSpeech`). Extra words a code word was split into
("get user by id" for `getUserById`) count against the code word.

### Where 0.3.4's 26% goes

Ordinary words in the coding prompts are 3.7% wrong (5.4% in holdout, 2.7% in prose). The
rest, 89% of synthetic's errors and 87% of holdout's, are code words. WER also counts a code
word split into four words as four errors, so the code words weigh more in it than they do
for someone reading the text. Of the 23 code words synthetic missed, 17 were heard right and
written wrong. Holdout's 20 split evenly. About half of the misheard ones look like `say`
reading raw strings oddly: `package.json` as "package dot just", plus `tsconfig`, `Dockerfile`
and `txt`. That's a judgement from the text; only real recordings can settle it.

Re-running every prompt in each voice on its own moves WER by up to 6 points (synthetic
25.9–31.9%, holdout 25.8–28.5%, prose 2.5–4.5%), and the code-word losses show up in all
three voices. So the cheapest gains are in writing code words (the word list and rules), not
in the speech model.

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

## Savi's voice

His own recordings (`just record-evals`, 2026-12-10: his mic, his room), Parakeet Clean, on
`c618cc6`, with `just eval --mine` and `just eval --mine messy`. The `say` column is the
same 30 prompts from the latest Parakeet row above. Not produced by `just scoreboard` yet.

| Same 30 dictation prompts | `say` voices | Savi |
|---|---|---|
| WER (%) | 13.9 | **24.5** |
| WER outside code words (%) | 3.1 | 6.1 |
| Code words written wrong (heard right) | 9 | 8 |
| Code words misheard | 6 | **13** |
| Prompts with every code word right | 16 of 30 | 13 of 30 |
| Transcription, median ms per clip | — | 75 |

| His 10 messy dictations (`evals/mine-messy.json`) | Savi |
|---|---|
| WER against the clean text (%) | 27.2 |
| Gate: sent to cleanup | 3 of 10 |
| Gate missed (skipped, still messy as heard) | **4 of 10** |

What his voice changes: writing code words is no worse than with `say` (8 against 9), but
hearing them is twice as bad (13 misheard against 6): "npm" as "N.t.pip", "xcodegen" as "X
COJO", "fyi.savi.morse" as "f yi.stabi. morse". Plain English holds up (6.1% WER outside
code words). So on his voice the gains are in hearing names: the word list and near-miss
matching, or a model that hears his accent better, not in the writing rules. The gate let 7
of his 10 messy lines skip cleanup, and 4 of those were still messy as heard, so the gate is
too lenient for how he talks. Each prompt is one take, run once.

## What the eval set can't tell us yet

Every clip is a `say` voice reading a script. That's fine for catching a regression from one
release to the next, but it isn't how Savi talks, and it says nothing about a real mic or a
room. The numbers that matter most for testers need his voice:

1. **Record the 30 synthetic prompts** with `just record-evals` (issue #12; the same sitting
   also records the messy dictations below and the assistant questions in
   `evals/questions-mine.json`, about 15 minutes in all). Then `just eval --mine` gives WER
   and code words on his voice and mic.
2. **Ten messy dictations of his own**, said the way he'd really say them: two with "um" or
   "uh", two with a repeated word, three corrections ("Tuesday, no, Wednesday"), and three
   with numbers or a "don't" in them, because those are what the meaning guard watches.
   Today the cleanup set's messy prompts are scripted, and Parakeet drops most of `say`'s
   "um"s, so the gate and the guard are only lightly tested. They're in
   `evals/mine-messy.json`, recorded in the same sitting; `just eval --mine messy` scores them.
3. **Five long ones**, 20 to 40 seconds each, since every clip on the board is under 7 s.

The clips stay in Application Support under the record-evals rules and never go in the
repo. Once they exist, the scoreboard should get a "his voice" column.
