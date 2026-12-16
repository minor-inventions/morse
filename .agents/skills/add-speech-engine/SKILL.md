---
name: add-speech-engine
description: Add a speech-to-text engine or model to Morse behind the SpeechToText protocol, local (Whisper, Moonshine, Qwen3-ASR) or cloud (Deepgram, AssemblyAI), with the loudness rule, ADR 0012 line, eval and speech-bench numbers. Use when someone says "add <engine> as a speech engine", "support <model> for transcription", "offer a second speech model", or "measure <engine> against Parakeet".
---

# Add a speech engine

Morse uses Parakeet through FluidAudio and Cohere Nano through MLX. ADR 0012 requires
each engine to implement `SpeechToText`. Parakeet stays the default and the
app never imports a vendor SDK. `docs/research/speech-providers.md` has the measured
numbers any new engine is judged against (Parakeet: 64 ms p50 after release).

## 0. Measure before you ship

An engine earns its place in `just speech-bench` first (`Tools/speech-bench`, its own
package; the app doesn't link it). #65 is the model: add a case for it in
`Tools/speech-bench/Sources/speech-bench/main.swift` (local engines in `Local.swift`, cloud
ones get their own file like `Deepgram.swift`), then:

```bash
just speech-bench --providers parakeet,<yours> --runs 5
```

The numbers the PR must show, next to Parakeet's from the same run: release → text p50/p90,
word accuracy, code-word prompts right, peak memory, download size. If it doesn't beat
Parakeet on something a user would pick it for (accuracy, languages, streaming, a slower
Mac), stop and report; that's a research PR, not an engine.

## 1. Files to touch

| File | Change |
|---|---|
| `Packages/MorseKit/Sources/MorseSpeech/<Engine>Speech.swift` | Implement `SpeechToText` with `name` and `transcribe(_:)`. Add `transcribe(_:words:)` and `prepare(words:)` only if the engine supports a word list. Follow `ParakeetSpeech.load` and report progress with `LoadStep` |
| `Packages/MorseKit/Sources/MorseSpeech/SpeechModel.swift` | A `static let` per model: stable `id` (saved in preferences, never renamed), `name`, `purpose`, `megabytes`. Add to `all`. Don't change `standard` |
| `Packages/MorseKit/Package.swift` | A vendor package, if any, is a dependency of `MorseSpeech` only. Commit `Package.resolved` with it |
| `Packages/MorseKit/Sources/MorseSpeech/SpeechEngines.swift` | Dispatch to the new engine in `SpeechEngines.load`. The app uses `SpeechEngines.loader`, which matches `SpeechModels.Loader` and forwards progress on the main actor |
| `Packages/MorseKit/Sources/morse-eval/main.swift` | Check that `just eval --model <id>` reaches the same engine through `SpeechEngines.load` |
| `App/SettingsView.swift` | Usually nothing: the speech picker lists `SpeechModel.all` |

Cloud engines also need: a key in the Keychain (as cleanup's `Keychain`/`KeyStore` in
`MorseModels`), the provider's no-retention flag set in code (Deepgram:
`mip_opt_out=true`), the connection opened only while the key is held or tapped on, and
logs with provider, model and timing, never audio or text. Streaming *start*/*finish*
calls are added to `SpeechToText` with the first streaming engine, per ADR 0012.

## 2. The silence rule

Speech models invent words from silence ("You"). `Pipeline` checks `Audio.loudness`
against `Audio.silence` before any engine sees a clip. A new engine must sit behind that
check, never be called around it. For a cloud engine, the check runs before audio goes
over the connection.

## 3. Tests (`Packages/MorseKit/Tests/MorseKitTests/`, with `tdd`)

- `SpeechModelsTests.swift`: update the catalog test (which models, which is default);
  extend "every listed model has an engine that can load it" to the new engine.
- `PipelineTests.swift`: the silence tests use a `FakeSpeech`; add one if the new engine
  changes how the pipeline calls speech (e.g. streaming), proving silence still skips.
- An `EndToEndTests.swift`-style test gated by an env var if it downloads or costs money.

## 4. Docs

- `docs/adr/0012-speech-provider-layer.md`: a line for the vendor under decision 4 (cloud)
  or the local-engine option it settles. Also what `scripts/network-guard.sh` needs to pass if it
  adds a URL or network API. A cloud engine also changes the privacy promise: update the
  README's and `docs/guide.md`'s privacy sections and AGENTS.md's Privacy rule wording only if what leaves the
  Mac changed.
- `docs/research/speech-providers.md`: the new bench numbers.
- `README.md` where it names Parakeet (setup, privacy, how it works) if users can now pick
  another engine; the AGENTS.md Layout row for `MorseSpeech`, which names the engines.

## 5. Checks

```bash
just eval
```

```bash
just eval --set evals/holdout.json
```

Run both with the new engine and with Parakeet; put code words x/30, word accuracy and ms
per clip for each in the PR. Use a release build for timing (`just live-test-release` for
key release → paste), since Debug is 2–4× slower. Then `just check`.
