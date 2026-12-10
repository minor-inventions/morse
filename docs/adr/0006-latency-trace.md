---
status: accepted
date: 2026-11-24
deciders: [Savi]
area: [performance]
code: [Packages/MorseKit/Sources/MorseCore/Trace.swift, Packages/MorseKit/Sources/MorseCore/TurnTimes.swift, Packages/MorseKit/Sources/morse-turns/, docs/quality/]
---

# 6. How Morse measures latency

Date: 2026-11-24. Status: accepted.

**Context.** The speed rule says: measure key release → text pasted, and don't make it
slower without numbers. Until now that was one log line, written after the clipboard was
put back, which is 500 ms after the paste. It read 699–847 ms on dictations whose text
had landed after about 200–350 ms, and it couldn't say where any of the time went. The
installed app was also a Debug build, where the speech model's Swift code runs 2–4×
slower than in the Release builds `just eval` uses, and nothing pointed that out.

**Decision.** Every dictation is timed by a `Trace` (MorseCore), started on key release:

- named spans: `stop` (the Recorder closing, including the wait for the last chunk of
  audio), `trim` (hands-free only), `to main`, `context` (waiting for the project's
  words), `transcribe`, `spelling`, `rules`, `cleanup` (when on), `paste` (⌘V sent).
  Time between spans shows as `gap`, so the parts add up to the total.
- each span is also an `os_signpost` interval, subsystem `fyi.savi.morse`, category
  `latency`, so Instruments (Logging → os_signpost) shows them on a timeline.
- one info log line per dictation, names and milliseconds only, never text:
  `3.7s of speech; release→paste 266 ms | stop 59, to main 0, context 0, gap 15, transcribe 187, …`
- **release→paste ends when ⌘V is sent.** Anything done to the clipboard afterwards
  (putting it back after a password paste) happens in the background and isn't part of it.

`just live-test` (and `just live-test-release` for an optimized build) checks it from
outside: Morse plays `say` recordings in place of the mic while a script presses the key,
and reports endings kept and key release → text visible in TextEdit, median and worst.
The hook that lets a recording stand in for the mic exists only in Debug and live-test
builds, and only when Morse is launched with `MORSE_LIVE_TEST=1`.

Added 2026-12-08: once the speech model is open, Morse logs `ready to dictate: N ms after
launch, model opened in M ms` (from the kernel's process start time). `just live-test --json`
reads it as cold start, and `just scoreboard` keeps release → paste p95, cold start, memory
and idle energy per release in `docs/quality/scoreboard.md`.

Added 2026-12-10: assistant turns are kept on the Mac too. macOS drops info-level log lines
within hours, so none of Savi's turns could be looked at later. Each turn's `TurnTimeline`
line is now logged at notice level (which macOS keeps), and the same numbers go to
`~/Library/Application Support/Morse/turns.jsonl`: one line per turn with the date, each
stage in milliseconds after the last word, how the turn ended (Smart Turn, the 2 s pause,
the key), whether the question went early and how many early ones were cancelled, and the
brain's model id and the voice's name. No words, no screen, nothing sent anywhere; owner-only,
the newest 1,000 turns. `just turn-times [N]` prints each step's median and slowest 10%.

**Consequences.** A latency claim in a PR comes with the trace line or live-test numbers.
The log line's format changed; anything reading "key release to paste" should read
"release→paste". The everyday app should come from `just install` (Release), not a
copied Debug build.
