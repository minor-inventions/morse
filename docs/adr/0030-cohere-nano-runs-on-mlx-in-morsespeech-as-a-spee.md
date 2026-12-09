---
status: accepted
date: 2026-12-08
note: "Savi picked ADR 0021's option 3 on 2026-12-09; this records how it was built."
deciders: [coordinator, Savi]
area: [speech, dependencies, network, performance]
extends: [0012, 0014, 0021]
related: [0005, 0017, 0019]
code: [Packages/MorseKit/Sources/MorseSpeech/CohereSpeech.swift, Packages/MorseKit/Sources/MorseSpeech/SpeechEngines.swift, Packages/MorseKit/Sources/MorseModels/ModelDownload.swift, Packages/MorseKit/Sources/MorseCore/CohereStyle.swift, Packages/MorseKit/Package.swift, scripts/guards.sh, scripts/pin-models.py]
---

# 30. Cohere Nano runs on MLX in MorseSpeech, as a speech model users pick

**Context.** ADR 0021 measured Cohere Transcribe 2 against Parakeet. Nano mishears about
half as many code words and barely gets worse when Savi talks fast, where Parakeet's
mistakes double. Savi picked option 3: offer Nano through MLX as a model users can switch
to, keep Parakeet as the default, no 2B for now. MLX in Swift means `mlx-audio-swift` on
`mlx-swift`, both MIT. Neither had been measured in Swift.

**Decision.**

- **The engine.** `CohereSpeech` in `MorseSpeech`, behind `SpeechToText`, beside
  `ParakeetSpeech`. English is passed explicitly and the model runs in its "clean" mode,
  which drops "um"s the way Parakeet Clean does. `SpeechEngines` picks the engine from the
  model's `engine`, so the app and `just eval` load any model the same way and import no
  vendor module. It's a new `SpeechModel`, "Cohere Nano" (`cohere-nano`), in the existing
  Settings list; Parakeet Clean stays `standard`.
- **The dependencies.** `mlx-audio-swift` 0.2.2 (Neywa-Labs, formerly Blaizzy) and
  `mlx-swift` 0.33.1, both `exact:` in `Package.swift`, every package pinned in
  `Package.resolved`. They bring ten more packages with them (swift-transformers,
  swift-huggingface, zstd, swift-jinja, swift-crypto and others). Only `MorseSpeech` may
  import any of them (`just guards`, rule 2). Building needs Apple's Metal compiler
  (`xcodebuild -downloadComponent MetalToolchain`), since MLX compiles its GPU code.
- **The download.** Only when the user picks Nano. Morse downloads it itself,
  `ModelDownload` in `MorseModels`: five files (565 MB) from
  `huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit` at commit `a672c2ff33b5`,
  into `~/Library/Application Support/Morse/Models/`. ADR 0014's rules hold: the commit is
  fixed, the size and SHA-256 of each file ship in `PinnedModel+Hashes.swift`
  (`scripts/pin-models.py` writes them), and every load checks every file before MLX reads
  it. A file that's missing or wrong is fetched again; a file Morse doesn't know is deleted.
  mlx-audio's own Hugging Face download code is never called: Morse loads from the checked
  folder. No token, no cookies, redirects only to Hugging Face's hosts (`*.hf.co`).
- **Its writing style.** Nano writes "2 minutes", "$420", "8%", "at 4.05", "PyTest",
  "content-type header", "up-d". Morse's stages were built on Parakeet, which writes what was
  said. An engine now has a `style`: rules that run on its text before every other stage
  (ADR 0005). Cohere's (`TextRules.cohere`) put numbers back as said in every place, and in
  code places turn a glued flag or header back into Parakeet's form, which the later stages
  already write as code (`up -d`, `Content-Type`). The spelling stage also matches a listed
  phrase run together into one word with a capital inside ("PyTest", "GHPR") or a file name
  with no spaces ("appmodel.swift"), and splits a word run onto the front of a listed file
  name ("OpenStatusView.swift" → "Open StatusView.swift"); a plain lowercase word never
  matches, so "attest" stays English. That last part applies to both engines; Parakeet's numbers didn't change.
- **Memory.** MLX keeps at most 128 MB of buffers for reuse (`cacheLimit`): as fast as no
  limit over 300 dictations, where no cache at all took twice as long. When the user
  switches away, the engine is let go once its last dictation finishes, and the cache is
  emptied.

**Measured** on Savi's Mac mini (M4 Pro), other sessions sharing it, in the app's own path
(`just test-e2e`, `just eval`, `just scoreboard`):

| | Parakeet Clean | Cohere Nano (MLX, Swift) |
|---|---|---|
| Load from disk, hashes checked, warmed up | 0.37–0.55 s (0.3.4–0.3.5) | 1.0 s |
| Transcribe, 5 s clip, 20 runs (p50 / p95) | 64 / 99 ms (ADR 0021) | 63 / 64 ms |
| Memory over 300 dictations | flat | flat: 0.000 MB more per dictation (Core ML's Cohere grew 11.7) |
| Memory with the model loaded | about 55 MB (0.3.5 idle) | about 660 MB more, given back on switching away |

The scoreboard rows for both, from the same branch, are in `docs/quality/scoreboard.md`.

**Consequences.** Users who talk fast or dictate code can pick a model that keeps up, at
570 MB of download and about 660 MB of memory while it's picked. The app grows by MLX and
the packages that come with it. A new contributor needs the Metal Toolchain to build. Text
stages now have a seam for an engine's own style, so the next engine is a `style` and its
rules, not edits to every stage. Revisit if mlx-audio-swift stops being maintained (Core ML
through FluidAudio is the fallback, once its Cohere leak is fixed), if a Nano build lands
that needs fewer packages, or if `just scoreboard --model cohere-nano` beats Parakeet on
every budget, which would make the case for ADR 0021's option 5.
