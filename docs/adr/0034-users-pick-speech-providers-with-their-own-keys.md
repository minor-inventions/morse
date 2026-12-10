---
status: accepted
date: 2026-12-08
deciders: [Savi]
note: "Savi accepted every recommendation on 2026-12-09: speech-to-text OpenAI-compatible batch first, then ElevenLabs Scribe and AssemblyAI; voices ElevenLabs next, then the OpenAI-shaped preset list, then Inworld or Cartesia; Phonon 31m as a second local voice; Parakeet Ultra as a trial; measure the clouds first. The body's \"Status: proposed\" is from when it was written."
area: [speech, network, privacy, dependencies]
supersedes: []
extends: [0012, 0027]
related: [0008, 0014, 0021, 0026, 0030, 0033]
code: [docs/research/speech-landscape.md, research/speech-landscape/, Tools/speech-bench/, Packages/MorseKit/Sources/MorseSpeech/PhononVoice.swift, Packages/MorseKit/Sources/MorseCore/CohereStyle.swift]
---

# 34. Users pick speech providers with their own keys, from a ranked shortlist, added in a set order

Status: **proposed**. Savi picks the providers; this records the evidence and the order the
research recommends. Evidence, sources and method:
[`docs/research/speech-landscape.md`](../research/speech-landscape.md); full notes and the scripts
behind the local numbers: `research/speech-landscape/`.

**Context.** Savi wants users to choose among the top speech providers with their own API keys,
in both directions (speech in for dictation and the assistant's ears, a voice out for its
answers), plus good open models that run on the Mac. Morse has seams for both: `SpeechToText`
(ADR 0012) with Parakeet and Cohere Nano behind it, and `TextToSpeech` (ADR 0027) with Kokoro,
and Fish Audio added as the first cloud voice (ADR 0033). The research on 2026-12-08 found:

- No cloud speech-to-text can beat Parakeet's 64 ms after release on this Mac: every cloud needs a
  round trip after the key comes up. The fastest accurate clouds finish 80–130 ms after speech on
  Artificial Analysis, roughly 140–190 ms here. They win on accuracy and languages; whether they
  win on Morse's code words is unmeasured for all but Deepgram (which didn't).
- The best open voice licensed for an MIT app is about 200 Elo below the best cloud voices.
- Four voice providers died or are dying (Hume, PlayHT, LMNT, and OpenAI's `/v1/audio/speech`
  on 2027-01-06).
- An OpenAI-shaped adapter in each direction reaches several providers and local servers for
  little work, but is batch. Every fast streaming provider has its own protocol.

- Measured on this M4 Pro (`docs/research/speech-landscape.md` §3–4): no open speech-to-text
  model beat Parakeet Clean with its word checker on Morse's 65 clips (9 of 30 / 11 of 20 prompts
  with a code word wrong, names around). Parakeet Ultra and TDT v3 in FluidAudio mishear half as
  many code words at the same 38 ms but weren't tuned with Morse's rules. Among open voices,
  Phonon 31m (Apache-2.0, in FluidAudio) started speaking in 13 ms with every word right; the
  0.5B+ voices took 0.6–5 s. No cloud provider was called.

**Decision (proposed).**

- **Off until picked, per direction.** As today: no cloud speech provider gets audio or text until
  the user picks it and enters a key. Local stays the default both ways (Parakeet, Kokoro).
- **Each cloud provider is an adapter in `MorseModels`**, behind `SpeechToText` or `TextToSpeech`,
  with a row in this ADR saying what's sent, to which host, and the privacy setting Morse sets
  (for example Deepgram's `mip_opt_out=true` on every request). Audio for speech-to-text leaves the
  Mac only while the key is held (or the assistant is listening), only to the picked provider.
  Logs keep timings and sizes, never audio or words. Keys live in the Keychain like cleanup's.
- **Provider, model and voice ids are data**, editable, never hard-coded in logic: they retire
  every quarter.
- **A cloud speech-to-text provider is offered for dictation only after `just speech-bench`**
  has measured it on Morse's clips with the word list, against Parakeet's release → text and code
  words. The assistant's ears can use one before that.

**Calls for Savi.** Recommendations are marked; every option is in the research doc's tables.

1. **Cloud speech-to-text providers, in order** (pick any subset):
   1. OpenAI-compatible batch (`gpt-transcribe`, Groq, Together): one cheap adapter, best
      self-serve code-entity score; first for the assistant's ears and an "accurate" mode.
      *(recommended first: smallest build, keys people already have)*
   2. ElevenLabs Scribe v3 Live: most accurate of the fast streamers; same key as ElevenLabs
      voices. Keeps data by default (zero retention is enterprise only).
   3. AssemblyAI STT-3.7 Realtime: nearly as accurate, keeps nothing once the account opts out.
   4. Deepgram Nova-3 / Flux: already measured here; per-request privacy; least accurate of these.
   5. Soniox v6: cheapest, strongest default privacy, middling accuracy.
2. **Cloud voices, after Fish** (pick any subset):
   1. ElevenLabs (Flash v2.5, v4 Turbo): top quality, character timings, the name users know.
      *(recommended next)*
   2. An OpenAI-shaped `/v1/audio/speech` preset list: Fish's compatible route, AssemblyAI, local
      servers. No word timings. *(recommended: small, and keeps local servers possible)*
   3. Inworld TTS-2: fastest and cheapest, best timings for marks, mid quality.
   4. Cartesia Sonic 3.6: keeps prosody across sentences, word timings.
   5. Speechify Simba 3.5: high quality, speaks whole sentences; latency unmeasured.
   - Not OpenAI's voices: they shut down on 2027-01-06.
3. **Open models to add**
   - Phonon 31m as a second local voice next to Kokoro (recommended): FluidAudio already runs
     it; a pinned download (ADR 0014) and a blind listen against Kokoro decide the default.
   - Parakeet Ultra (or TDT v3) as a trial, not a default (recommended): run it through
     `just eval` with the word checker and Cohere Nano's number rule; it replaces nothing unless
     it beats Parakeet Clean there.
   - Not now: Qwen3-ASR, Granite (slower, no better here), any non-commercial or research-only
     voice (Fish's open weights, Voxtral TTS, VibeVoice), Piper (GPL).
4. **Measure the clouds first?**
   - Yes: add the five speech-to-text providers and five voices to `Tools/speech-bench` as
     research code; Savi runs them with his keys (well under $1 in all) before any ships.
     *(recommended)*
   - No: build adapters straight from the published numbers.

**Consequences.** Every cloud adapter is a new kind of network call and needs its row here, the
network guard and a Keychain item; streaming ones are one WebSocket protocol each, so the list
should stay short. Users get choice and the accuracy and languages local can't match, at the
cost of their voice or answers leaving the Mac when they pick a cloud. Revisit when a cloud
provider beats Parakeet on code words in `just speech-bench`, when an open voice closes the gap
on the arenas, or when a shortlisted provider retires a model (check the notes' dates first).

## Built: the two local choices (2026-12-09)

Measured on Savi's Mac mini (M4 Pro), other sessions sharing it.

**Phonon 31m, a second voice on this Mac.** `PhononVoice` in `MorseSpeech`, behind
`TextToSpeech`, runs FluidAudio's Core ML build (`PocketTtsSmallManager`, `.phonon31m`, the
pack's default voice) and streams 80 ms pieces. It downloads only when picked: one folder,
`phonon/phonon-31m-en`, of `FluidInference/pocket-tts-coreml` at `c2e998e269e4`, about 170 MB,
pinned and hashed like every other model (ADR 0014; Apache-2.0). Settings → Assistant → Voice
→ On this Mac gets a Model pick, Kokoro or Phonon; Kokoro stays the default until Savi's blind
listen. The picked one is also the voice behind a cloud voice when it fails.
`MORSE_LIVE_VOICE=1 just test --filter VoiceComparison`, the same ten answers through each,
three rounds, warm:

| | Kokoro | Phonon |
|---|---|---|
| First audio after a sentence is asked for, p50 / p90 | 137 / 166 ms (whole sentence) | **11 / 14 ms** (first 80 ms piece) |
| Real-time factor (render time / audio length) | **0.033** | 0.055 |
| Process memory added by loading and warming | 228 MB | 230 MB |
| Words Parakeet hears back wrong, of 254 | 5 | 6 |

Both are intelligible; the misses are Parakeet's as much as the voices' ("at330", "poll
request"). Phonon makes its audio more slowly overall but starts speaking a tenth of a
second sooner per sentence. Which sounds better is the blind listen's call. Core ML's Neural
Engine memory may not show in the process's footprint.

**Parakeet Ultra, an English trial.** A new `SpeechModel`, "Parakeet Ultra" (`parakeet-ultra`),
running the same pinned files as Parakeet Multilingual (so one download serves both) with a
style (`TextRules.ultra`): Cohere Nano's number rules, plus one rule that writes words Ultra
joins with hyphens ("speech-to-text", "on-change") apart again in code places, as Parakeet
writes them. Multilingual keeps its digits: the number rules write English. The word checker
runs as for every Parakeet. Picked over TDT v3: FluidAudio rates it above v3, the research
measured them close, and Morse already pins it.

`just scoreboard` against Parakeet Clean (synthetic / holdout): WER 12.0 / 13.4% against
13.9 / 20.4%; code words misheard 4 / 6 against 6 / 10; prose 1.9% against 3.8%; fast file
names 2 of 14 against 3; but code words heard right and written wrong 13 / 8 against 9 / 5,
and prompts with a code word wrong 15 / 12 against 14 / 13. It doesn't beat Parakeet Clean on
every count, so **Parakeet Clean stays the default** and Ultra stays an option on trial. The
written-wrong gap is glued words ("appmodel.swift", "npm rundev") that need the word list's
help, not a style rule. Revisit if that closes.
