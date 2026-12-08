# Hex compared with Morse

*Research, 2026-12-07. Read from a shallow clone of
[anomalyco/hex](https://github.com/anomalyco/hex) at its `dev` head of that day (Hex 3.7.0).
None of it was built or run. It's MIT licensed (© 2026 Christopher Langton), so short
snippets could be quoted with attribution; this doc describes ideas and points at files
instead. Hex paths are relative to its repo root; Morse paths to this one.*

## Summary

Hex is the closest open-source product to Morse: hold a key, Parakeet transcribes on the
Mac, the text is pasted. It is also about fifty times bigger. Hex is ~500k lines of Rust in
one binary (plus ~71k in `crates/`), runs on macOS, Windows, Linux, and has iOS and Android
keyboards, meeting recording, screen annotation, a CLI, a local HTTP API, an MCP server and
around 90 Labs switches. Morse is ~9k lines of Swift for one job on one OS.

The repo has 9.9k stars, 2,857 commits since July 2026 and 200–440 commits a week lately.
It doesn't take outside pull requests: issues go to an agent pipeline (`opencodejr[bot]`
authored the head commit) behind a deterministic policy check. 300 issues were opened in the
ten days before this was written, most of them Linux, Windows, meetings and mobile
keyboards.

For Morse, the useful parts are small and on the dictation path: how Hex pastes (layout-
aware ⌘V, transient clipboard marks, per-app pacing), how it guards a model's rewrite, how it
handles the end of a recording, its fast local cleanup model, and a check that stops agents
adding network calls. Most of the rest is scope Morse has already said no to
(`SCOPE.md`, `.out-of-scope/cross-platform.md`) or would break Morse's privacy rule.

Two things in Hex's README don't match its code. "Parakeet Unified English writes while
you talk" is true only with Labs › Live text on; by default the whole clip is decoded once,
after release, because the streamed text lost its final punctuation
(`src/transcription/engine/slot.rs:195-201`, issue #1933). And Hex publishes no absolute
release → paste number, only relative ones ("~136 ms faster paste",
`docs/releases/3.6.0.md`).

## Side by side

| | Hex 3.7.0 | Morse 0.3.3 |
|---|---|---|
| Platforms | macOS (Apple silicon), Windows x64/ARM64, Linux X11/Wayland, iOS and Android keyboards | macOS 15+, Apple silicon |
| Language, size | Rust, ~500k lines in `src/` plus 71k in `crates/`; ~875 crates in `Cargo.lock` | Swift 6, ~9.2k lines in `App/` and `Packages/MorseKit/` |
| UI | Rune, their own GPU UI toolkit on wgpu/Metal (`src/rune_ui`, 130k lines); Metal HUD "dot scope" at the top of the screen | SwiftUI/AppKit; menu bar mark, bottom pill, one popover (ADR 0004, 0011) |
| Key | Option alone by default; CGEventTaps (`src/suppression/tap.rs`); hold, toggle, double-tap lock; Caps Lock, mouse and mic-key options in Labs | ⌥Space by default, any key or a lone modifier; hold or tap; NSEvent monitors plus KeyboardShortcuts (`App/KeyMonitor.swift`) |
| Mic | cpal, **kept open between dictations by default** (`release_microphone_while_idle: false`, `src/app_settings.rs:494`), 10 s ring buffer, 450 ms pre-roll (`src/dictation.rs:81-99`) | AVAudioEngine made once, mic open only between key down and up (`MorseAudio/Recorder.swift`) |
| Speech runtime | transcribe.cpp (ggml, GGUF) on Metal; no Neural Engine (`src/parakeet.rs:1186-1206`); Apple SpeechAnalyzer as an option | FluidAudio Parakeet on the Neural Engine (CoreML) (`MorseSpeech/ParakeetSpeech.swift`) |
| Models | ~15: Parakeet Unified English (default, 731 MB Q8), Parakeet v2/v3, Whisper, Cohere Transcribe 2, Qwen3-ASR, Nemotron, Granite, one-language models, your own GGUF | Parakeet Clean (440 MB) and a picker (`MorseSpeech/SpeechModels.swift`) |
| Languages | ~40 for speech with auto-detect; UI in 14 | English |
| Streaming | Batch by default; live text in Labs, with fallback to the whole clip | Batch |
| Silence | Level gate plus Silero VAD; drops "Thank you"/"Okay" when VAD heard nothing (`src/transcription/subtitle_credits.rs`) | `Audio.loudness` gate before the model |
| Word list | 500 entries; decoder biasing for Parakeet, prompt for Whisper; words on screen (on by default); learn from corrections (on by default) | Starter words, project names from Claude Code, user words, click-to-fix; FluidAudio word checker |
| Text stages | Modes per app and per website, each with replacements, styles, transforms, rewrite (`src/dictation/processor.rs:570-770`); user scripts in QuickJS | Spelling → rules per place → cleanup (ADR 0005) |
| Local cleanup | 32 MB token tagger, on by default (fillers, restarts, self-corrections, punctuation, numbers); Apple Intelligence options | None yet; deterministic gate skips cleanup when there's nothing to clean (`MorseCore/CleanupGate.swift`) |
| Cloud cleanup | Only through a running OpenCode on loopback; one non-streamed request, 30 s deadline | Seven provider presets with your key; streamed, backup request after 1 s (ADR 0009) |
| Paste | ⌘V with layout-aware keycode, transient clipboard type, restore when the app has read it, typing for Chromium 155/156 and remote desktops (`src/paste/`) | ⌘V with layout-aware keycode; the dictation stays on the clipboard, and only a password paste puts the old clipboard back, once the field has read it (`MorseInsert/ClipboardRestore.swift`) |
| History | On disk, 7 days by default, searchable; Paste last on ⌥⇧V | In memory only, gone on quit (`MorseCore/RecentDictations.swift`). Since ADR 0013: on disk, 7 days or 500 |
| Errors | HUD event per failure; reasons only with Labs › Failure notices, except paste refused | `!` mark and pill text for every `Problem` (`MorseCore/Problem.swift`) |
| Network | Model downloads (Hugging Face, GitHub releases), update manifest every 10 min on dev, OpenCode on loopback, opencode.ai for two opt-in features | Model downloads, cleanup to the provider you picked, daily update check (ADR 0003, 0008, 0010) |
| Keys | Stores none; borrows OpenCode's | Keychain (`MorseModels/Keychain.swift`) |
| Telemetry | None found | None |
| Updates | Own updater; unsigned JSON manifest over HTTPS, SHA-256 per file, then `codesign` against a pinned requirement before an atomic bundle swap (`src/updater/macos.rs`) | Sparkle with EdDSA-signed feed, notarized DMG (ADR 0010, `docs/RELEASING.md`) |
| Tests | ~5,530 `#[test]`, 244 PNG goldens, nextest with hang limits | 343 `@Test`, snapshot scenes, evals |
| Accuracy evals | WER per model copied from upstream sources (`src/transcription/model_benchmarks.rs`); offline vocabulary scripts | `just eval`: code words x/30, word accuracy, per-rule fire counts, own-voice recordings |
| Speed checks | strobe: base vs head builds, alternating runs, results in PR bodies (`docs/perf.md`); stops at "processed", no paste | Trace per dictation (ADR 0006) and `just live-test` to text visible in TextEdit |

## Worth taking

Built since (2026-12-07, one PR): 1 (transient clipboard), 2 (⌘V by character), 3 (the
network guard in `just check`), 4 (the meaning guard, ADR 0005) and the paste-last half of
6 (⌥⇧V, since removed: the dictation now stays on the clipboard, so ⌘V does the same).
The rest is as written.

Ranked by value to Morse users divided by effort. Effort: S is under a day, M a few days, L
a week or more. "Pipeline" is where it sits in ADR 0005's stages.

**1. Mark pasted text as transient for clipboard managers.** S, no ADR.
Hex writes `org.nspasteboard.TransientType` and `org.nspasteboard.AutoGeneratedType`
alongside the text (`src/paste/macos.rs:737-739`), so Raycast, Maccy, Paste and Alfred
skip it. Today every Morse dictation lands in the user's clipboard history on disk, which
is exactly the store-what-they-said our privacy rule forbids, just in someone else's app.
Fits `MorseInsert/Inserter.swift` in two lines. Test with one clipboard manager.

**2. Press ⌘V by character, not by keycode.** S, no ADR.
Morse posts keycode 9 (`Inserter.swift:12`, "V on QWERTY layouts"). On a Dvorak layout
that key is "." and macOS reads the result as ⌘. instead of ⌘V; on other non-QWERTY
layouts it's a different key again. Hex finds the key that types "v" in the current layout
with `UCKeyTranslate` and rebuilds that map when the input source changes
(`src/keyboard.rs`, `src/keyboard_input_sources/macos.rs`). I haven't reproduced the Dvorak
failure on Morse; the first step is to switch layouts and try. Fits `MorseInsert`.

**3. A check that flags new network calls.** S–M, no ADR (it enforces the existing rule).
Hex's agent PRs pass `.github/agent-policy/check.ts`, run from the base branch so a patch
can't edit its own check. It flags any added URL or host, network API, process spawn,
`unsafe`, encoded blob or hidden Unicode, and big diffs. Morse is written by agents too, and
"no new network call without an ADR" is enforced only by review. A `just check` step that
fails when a diff adds a URL literal or a `URLSession`/`NWConnection` use without touching
`docs/adr/` would make it checkable, which is where AGENTS.md says such rules belong.

**4. Stricter guard on what cleanup returns.** S, no ADR.
Morse already rejects a reply that's empty, cut off or longer than what was said
(`MorseModels/Cleanup.swift:53`). Hex's Apple Intelligence cleanup also rejects one that
changes any digit or adds, drops or swaps a negation, counted on the text as heard
(`src/dictation/apple_cleanup.rs:303-330`). "Don't deploy" → "deploy" and "port 3000" →
"port 300" are the cleanup mistakes that hurt most in a terminal. Pipeline stage 3, a few
lines plus tests and a `just eval --set evals/cleanup.json` run.

**5. A small local cleanup model for the easy cases.** L, ADR yes.
Hex's "Clean up what I say" is on by default: a 32 MB ModernBERT token tagger that labels
fillers, restarts and "X, I mean Y" corrections, punctuation, casing and number spans, then
applies only safe edits (never deletes digits, URLs, code, negations or protected words;
any failure returns the raw text) (`docs/cleanup-v3-runtime.md`,
`src/dictation/cleanup/`). It runs through Core ML on the CPU at about 1 ms a chunk, with a
350 ms budget; their note says the Neural Engine was 3–4× slower and took 8.1 s to load
(`src/cleanup_tagger.swift:10-12`). This is ADR 0009's "local model for the easy cases"
step (Superwhisper and VoiceInk ship small local models too): cleanup with no key, no network and
roughly no added latency, with the cloud model only for what the tagger can't do. It would
be a `Cleanup` behind the existing protocol, run after the `CleanupGate`. The weights are
Hex's own, fine-tuned from Apache-2.0 ModernBERT and downloaded from Hex's GitHub releases
(`THIRD_PARTY_NOTICES.md`, "Cleanup Tagger"). Using them means a new download host and a
licence check on the weights themselves; training our own means building the labelled set.
Either way it needs an ADR and Savi's call.

**6. Paste last, and keep the text when a paste fails.** S, no ADR.
⌥⇧V pastes the previous dictation again (`src/dictation/paste_last.rs`), and a paste that
fails still keeps the text for it (`src/dictation/modes/output.rs:383-389`). Morse has the
text in memory already (`RecentDictations`); this is one more shortcut in Settings → Keys
and no new UI. Useful when the paste landed in the wrong window.

**7. Words on screen.** M, no ADR (Accessibility, at key press, local).
On each dictation Hex reads up to 24 uncommon words from the focused window's Accessibility
tree within 150 ms and feeds them to the speech model's word biasing
(`src/dictation/screen_vocabulary.rs`). It blocks screen-scraped `camelCase` from rewriting
ordinary prose (3.6.0 notes). Morse learns names only when Claude Code runs in the terminal
in front; `docs/PLAN.md` lists code editors as not done. This would extend `MorseContext`
to any app, read only while the key is held, so it fits the privacy rule. Pipeline: spelling
stage, as a source below the user's own words.

**8. Adaptive release tail.** S–M, no ADR.
Hex decides how long to keep recording after the key comes up from the audio itself: 40–200
ms if it's already quiet, up to 600 ms if the user is mid-word, ending after 160 ms of quiet
(`src/dictation/release_tail.rs`, `src/dictation.rs:155-180`). It also pads Unified
English with 400 ms of zeros so the last word and full stop come out
(`src/transcription.rs:62-65`). Morse waits up to 150 ms for the last mic chunk
(`Recorder.longestTailWait`). The win is fewer clipped last words when people let go early,
and a shorter `stop` span when they don't. `just live-test` already reports endings kept,
so it can be measured before and after.

**9. Paste pacing per app, and typing where ⌘V gets dropped.** S, no ADR.
Hex leaves 3 ms between key events for local apps and 15 ms for remote desktop and VM
clients, which otherwise read ⌘V as "v" (`src/paste/pacing.rs`). It types instead of
pasting into apps that embed Chromium 155/156, whose ⌘V races its own clipboard
notification (`src/paste/macos/chromium.rs`). Morse posts down and up with no gap. Only
worth doing for the remote-desktop case once someone reports it; the Chromium bug is fixed
in 157.

**10. Long dictations: transcribe finished parts while still recording.** M, no ADR.
Once a capture passes 12 s and the user pauses for 650 ms, Hex decodes the audio so far in
the background, so release only has the tail left
(`src/transcription/engine/pause_chunks.rs`). Morse's 186 ms is for short sentences; a
minute of hands-free talking costs more. Worth it only if the trace shows long dictations
are slow; measure first.

## Where Morse is already ahead

- **Cloud cleanup speed.** Hex sends one non-streamed request to OpenCode with a 30 s
  deadline and no backup. Morse streams, keeps the connection warm, sends a backup after
  1 s, skips cleanup when there's nothing to clean, and falls back to plain text on a
  budget (ADR 0009).
- **Bring your own key.** Hex has no keys of its own and reaches cloud models only through a
  locally running OpenCode. Morse has seven presets and any OpenAI-compatible server, with
  keys in the Keychain.
- **Mic only while asked.** Hex keeps the mic open by default to get warm starts and
  pre-roll. Morse opens it on key down and still pastes in about 186 ms.
- **Accuracy evals.** Hex's per-model WER numbers come from upstream sources with unknown
  hardware (`src/transcription/model_benchmarks.rs` says so). Morse scores code words, word
  accuracy, prose and the cleanup gate on its own test sets, and on the user's own voice.
- **Latency measured to the paste.** Hex's strobe bench stops before paste and its log line
  has no published figure. Morse's trace and live test go to text visible in the app.
- **Update security.** Sparkle checks an EdDSA-signed feed; Hex's manifests are unsigned
  and it relies on HTTPS, hashes and `codesign` (`docs/releasing.md`).
- **Errors you can see.** Morse shows every `Problem` in the mark and pill. Hex hides most
  failure reasons unless Labs › Failure notices is on.
- **Size.** One person can read all of Morse. Hex's own rules cap files at 1,500 lines and
  still carry seven exceptions; `src/rune_ui` alone is fourteen times Morse.
- **Neural Engine.** Morse runs Parakeet on the ANE through FluidAudio; Hex runs it on Metal
  through ggml and needs a forked "residency heartbeat" to keep weights warm.

## Not worth copying

- **Keeping the mic open and pre-roll.** It saves clipped first syllables, but it breaks
  Morse's rule that the mic runs only while the user asked. If first words get clipped, fix
  it after key down.
- ~~**Saved history on disk.** Hex keeps 7 days of text by default. Morse's rule is never to
  store what the user said; Home in memory is the deliberate answer.~~ Superseded by
  [ADR 0013](../adr/0013-local-history.md): Morse now keeps 7 days on the Mac too.
- **Learn from corrections by reading the field back.** Hex watches the field for 5 minutes
  after a paste (`src/dictation/correction_watch.rs`). That reads what the user typed after
  they stopped asking Morse for anything. Morse's click-to-fix gets the same signal on
  request.
- **Modes per app and website, user scripts, QuickJS.** ADR 0005 chose fixed stages, no
  plugin system and no DSL. Hex shows where the other road goes: 11 steps, a trust system
  for scripts, and an Output pane you can only edit by asking a coding agent.
- **Labs with ~90 switches.** Morse's minimal-UI rule says no to toggles nobody asked for.
- **Meetings, Annotate, mobile keyboards, Windows and Linux, CLI and local API.** Out of
  scope (`SCOPE.md`). The CLI and MCP server are worth a look when stage 2's `MorseServer`
  starts, not before.
- **Their own UI toolkit and updater.** Rune and a custom updater make sense for three OSes
  and a team; Morse has SwiftUI and Sparkle.
- **More speech models and languages.** Each one is a download, a test and a support
  surface. Add when users ask, through the model picker.
