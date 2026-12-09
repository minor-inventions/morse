---
status: accepted
date: 2026-12-08
note: "Savi picked option 3 on 2026-12-09: Nano through MLX, opt-in; no 2B; Parakeet stays the default. Built in ADR 0030."
deciders: [Savi]
area: [speech, dependencies, performance]
related: [0012, 0014, 0017, 0019]
code: [research/asr-cohere/, Tools/speech-bench/]
---

# 21. Cohere Transcribe 2 could join Parakeet as a local speech engine; Savi picks which, if any

Status: **accepted**, option 3 (Savi, 2026-12-09): Cohere Nano through MLX as a model users
can pick, Parakeet still the default, no 2B for now. How it was built, the new dependencies
and the numbers measured in the app's own Swift path:
[ADR 0030](0030-cohere-nano-runs-on-mlx-in-morsespeech-as-a-spee.md). The rest of this
record is the evidence as it stood when it was proposed. Evidence and method:
[`docs/research/cohere-transcribe.md`](../research/cohere-transcribe.md); scripts to rerun
it: `research/asr-cohere/`.

**Context.** After the code-words stage (ADR 0017, #91), most of Morse's remaining error is
code words the speech model mishears. Cohere released Transcribe 2 (2B parameters) and
Transcribe 2 Nano (450M) on 2026-12-07 under Apache-2.0, claiming better code-term accuracy
than Parakeet (VoiceCodeBench entity match 87.8 and 86.6 against 77.7; the card says so).
They run on a Mac three ways: Core ML through FluidAudio 0.18.6 (which Morse already uses
for Parakeet), MLX, and GGUF. Neither model can be given a word list or stream words while
you talk.

We ran Morse's own test sets through each, on Savi's Mac mini (M4 Pro), `say` audio only.
"Prompts wrong" is prompts with any code word wrong; pairs are synthetic / holdout.

| Model, runtime | WER (%) | WER outside code words (%) | Code words misheard | Code words written wrong | Prompts wrong | Prose WER (%) | Transcribe p50 / p95 (ms) | Download |
|---|---|---|---|---|---|---|---|---|
| Parakeet, Core ML (today) | 13.9 / 20.4 | 3.1 / 5.4 | 6 / 10 | 9 / 5 | 14 / 13 | 3.8 | 64 / 99 | 540 MB |
| Nano, Core ML | 12.0 / 17.2 | 4.3 / 4.7 | 3 / 5 | 12 / 12 | 14 / 13 | 8.3 | 135 / 162 | 530 MB |
| Nano, MLX (Python) | same text as Core ML | | | | | | 39 / 57 | 568 MB |
| 2B, Core ML | 9.7 / 15.1 | 0.0 / 1.6 | 2 / 2 | 13 / 13 | 13 / 12 | 8.9 | 602 / 641 | 4.25 GB |
| 2B, MLX (Python) | 9.7 / 14.5 | 0.0 / 1.6 | 2 / 2 | 13 / 12 | 13 / 11 | 8.9 | 183 / 231 | 2.57 GB |

What that says:

- Cohere hears code words better: misheard drops by half (Nano) or more (2B).
- With a project's names around, as in real use, prompts wrong are a tie: Parakeet 9 / 11,
  Nano 9 / 12, 2B 10 / 12. Morse's near-miss matching (ADR 0019) and Parakeet's word
  checker already catch most of what Parakeet mishears when the names are there.
- Fast speech is the exception. At 5.9 words a second (`say -r 350`, against 3.3
  normally), prompts wrong with names around: Parakeet 17 / 18, Nano 11 / 12, 2B 10 / 10.
  Parakeet's misheard code words more than double (6 / 10 → 14 / 21); Cohere's barely move
  (Nano 4 / 6, 2B 2 / 5). Savi has seen this: "open app model dot swift" said fast comes out
  differently, and the near-miss matcher can't fix it.
- Whole prompts barely improve at normal speed, because Cohere writes code words in its own style
  ("PyTest", "content-type", "GHPR create") and Morse's rules were tuned on Parakeet's. Most
  of Cohere's remaining misses are written wrong, which Morse's own stages can fix.
- Prose gets worse only because Cohere writes numbers as digits ("2 minutes", "$420").
- Through FluidAudio's Core ML pipeline, memory grows about 11.7 MB per dictation and isn't
  given back (4 GB after 390). Parakeet in the same library doesn't do this.
- No model wrote anything on silence or noise, including noise loud enough to pass the
  silence gate.
- On the release scoreboard's budgets (`docs/quality/budgets.json`), both Cohere models
  fail prose WER (≤ 4.8%) and holdout code words written wrong (≤ 10) as they stand; 2B
  on Core ML also fails transcribe p95 (≤ 250 ms).

**Options.** Savi picks; more than one can be true.

1. **Keep Parakeet only.** Nothing to build. Code-word work stays in Morse's own stages
   (#92, near-miss matching) and the word list.
2. **Offer Nano as a second engine through FluidAudio (Core ML).** No new dependency: bump
   FluidAudio 0.18.4 → 0.18.6 and add a `CohereSpeech` behind `SpeechToText` (ADR 0012).
   Pinned per ADR 0014 at `FluidInference/cohere-transcribe-2.0-nano-coreml@98f452ae`.
   Adds ~70 ms after release (about 290 ms to paste instead of 220). Needs first: the leak
   fixed in FluidAudio, a FluidAudio that loads the Neural-Engine-safe files the model card
   recommends, and a test on an M1 or M2.
3. **Offer Nano through MLX instead.** Fastest measured (39 ms p50 in Python). In the app
   it would be `mlx-audio-swift` (MIT) on `mlx-swift` (MIT): new dependencies and an ADR
   line for them, runs on the GPU, and its Swift speed and memory haven't been measured.
4. **Offer 2B for people who want the most accurate.** Best hearing measured, but a 4.25 GB
   download and 183 ms per clip on MLX (602 on Core ML), and 3.6 GB of memory.
5. **Replace Parakeet as the default with Nano.** Only after the rules learn Cohere's
   style and the scoreboard passes its budgets with it, measured on Savi's own voice.

GGUF (CrispASR, C++) wasn't measured and isn't listed: it brings a C++ build into the app
for no measured gain over the other two.

**Recommendation (not a decision).** Option 1 now, with option 2 as the next step once its
three preconditions are met, and option 5 never without the scoreboard. At normal
speed the hearing gain doesn't turn into more prompts right (with names around it's a
tie), and Parakeet is twice as fast through the runtime we already ship. Fast speech is the
strongest case for Cohere: if Savi dictates fast, Nano is worth moving up, and his own
recordings at his own pace would show it.
Before building anything, two cheap checks would settle the most: run `just record-evals`
recordings through `research/asr-cohere/run.sh` (the gain is measured on `say` voices
only), and report the memory leak to FluidAudio. If the MLX Swift port turns out as fast as
the Python one, it becomes the better runtime for option 2, at the cost of new
dependencies.

**Consequences.** If option 2 or 3 is picked: a second model download users opt into, a
new `SpeechModel` entry, a pinned commit and hashes, rules and code-word tuning measured
against both engines, and the word list working only as replacements with Cohere (it can't
boost words the way Parakeet's word checker does). Nothing here changes what leaves the
Mac: both runtimes are local, and the only network use is the pinned model download.
Revisit when FluidAudio fixes the leak, or when a recorded-voice set exists.
