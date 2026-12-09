---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [network, dependencies, speech]
code: [Packages/MorseKit/Sources/MorseSpeech/PinnedModel.swift, Packages/MorseKit/Sources/MorseSpeech/PinnedModel+Hashes.swift, Packages/MorseKit/Sources/MorseSpeech/PinnedModel+VoiceHashes.swift, Packages/MorseKit/Sources/MorseSpeech/SpeechModels.swift, scripts/pin-models.py]
---

# 14. Speech models come from a fixed commit, checked against hashes Morse ships

Date: 2026-12-08. Status: accepted.

**Context.** Morse downloads its speech models (Parakeet Clean, Verbatim and Multilingual,
and the word checker, Parakeet CTC 110M) through FluidAudio from Hugging Face, the first
time each is used: 100 to 600 MB each. Until now FluidAudio fetched them from each repo's
`main` branch, and checked each file only against hashes the same server listed. Whoever
can push to the FluidInference repos on Hugging Face could change the model every new
Morse install runs, and a routine update there changed it under a released Morse with no
review (`docs/security/threat-model.md`, section 5). The environment variables
`REGISTRY_URL` and `MODEL_REGISTRY_URL` could also move the download to another host.

**Decision.**

- **One commit per model.** Every download comes from the Hugging Face commit Morse pins,
  never `main`, through FluidAudio's `ModelRegistry.revisionOverrides`. The registry is
  set to `https://huggingface.co` in code, so the environment can't move it.
- **Morse's own hashes.** The size and SHA-256 of every file in each model ship inside
  Morse (`Packages/MorseKit/Sources/MorseSpeech/PinnedModel+Hashes.swift`, and the voices'
  in `PinnedModel+VoiceHashes.swift`). After a download,
  and on every load, each file in the model's folder is checked against them before the
  model is loaded: about 0.2 to 0.4 s per model on an M-series Mac, off the dictation path.
  A file Morse doesn't know, a link, or a file whose size or hash differs fails the check.
- **A mismatch fails clearly.** The model isn't loaded, its folder is deleted so the next
  try downloads it again, and the pill says "The speech model download didn't match, so it
  wasn't used." with Settings… to pick again. The log names the files, never anything said.
  The model already in use keeps working.
- **Models downloaded before pinning** are kept when every file already matches the pinned
  commit: Morse marks the folder with that commit (FluidAudio's `.fluidaudio-revision`
  file), so it loads offline as before. A folder that doesn't match is downloaded again from
  the pinned commit.

**Pinned models.** `scripts/pin-models.py` writes the hash file. It lists each repo at the
commit on Hugging Face, checks every file FluidAudio downloaded on this Mac against that
listing (LFS SHA-256, or Git blob hash), and refuses to write if any differs. To move a pin
or bump FluidAudio: download the models with the new version, run the script (`--keep` to
re-check the current commits), read the diff, and say in the PR what changed in the model.
`MORSE_LIVE_MODELS=1 just test --filter PinnedDownload` downloads the word checker from its
pin and checks it; `MORSE_CHECK_MODELS=1 just test --filter InstalledModels` checks the
models already on the Mac.

| Model | Repository | Commit |
|---|---|---|
| Parakeet Clean, Parakeet Verbatim | `FluidInference/bark-3.0-coreml` | `73b0c0da665d` |
| Parakeet Multilingual, Parakeet Ultra (the same files, ADR 0034) | `FluidInference/parakeet-ultra-coreml` | `95eaa59a39d4` |
| Word checker (CTC 110M) | `FluidInference/parakeet-ctc-110m-coreml` | `accdafd8cf8a` |
| Kokoro voice and its pronunciation files (assistant, ADR 0027) | `FluidInference/kokoro-82m-coreml` | `2a6fab11d9a5` |
| Phonon 31m voice, the `phonon/phonon-31m-en` pack (assistant, ADR 0034) | `FluidInference/pocket-tts-coreml` | `c2e998e269e4` |

**Consequences.** A model update on Hugging Face reaches users only through a Morse
release that moves the pin. FluidAudio bumps now need a re-pin when they change which files
a model has, or the check fails on first download, which the live test catches. On a Mac
that runs builds from before and after this ADR, each one sees the other's folder as stale
and downloads the model again when switching. Writing FluidAudio's revision marker ties
Morse to how FluidAudio 0.18.4 names it; if that changes, already-downloaded models
download once more, online.
