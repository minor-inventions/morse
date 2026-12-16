# Cohere Transcribe 2 against Parakeet, on Morse's own test sets

Measured 2026-12-08 on Savi's Mac mini (Apple M4 Pro, 24 GB, macOS 26.6), with other
sessions sharing the Mac, so timings can be a few ms high. Prerecorded `say` audio only: no
microphone, no Cohere API, no account. Proposed decision: [ADR 0021](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0021-cohere-transcribe-2-could-join-parakeet-as-a-loc.md). Scripts to
rerun all of it: `research/asr-cohere/`.

## Summary

- **Cohere mishears far fewer code words than Parakeet.** Code words misheard (letters
  wrong), synthetic / holdout: Parakeet 6 / 10, Nano 3 / 5, 2B 2 / 2. That's the error the
  scoreboard says is left after the code-words stage (#91). The 2B model got every plain word
  right on synthetic and 2 wrong on holdout (0.0% / 1.6% WER outside code words, Parakeet
  3.1% / 5.4%).
- **But whole prompts don't get more right yet.** Prompts with a code word wrong: Parakeet
  14 of 30 / 13 of 20, Nano 14 / 13, 2B 13 / 12. Cohere writes code words in its own style
  ("PyTest", "content-type", "GHPR create", "up-d"), and Morse's rules and code-words stage
  were tuned on Parakeet's style, so "written wrong" goes up (Parakeet 9 / 5, Nano 12 / 12,
  2B 13 / 13). Of the prompts Cohere still gets wrong, most are only written wrong
  (Nano 19 of 27, 2B 21 of 25): fixable in Morse's own stages, not in the model.
- **With a project's names around, as in real use, it's a tie.** Morse's near-miss
  matching (ADR 0019, #98, merged during this work) fixes many of Parakeet's mishearings
  from the names on screen or in the project. With names around, prompts wrong: Parakeet
  9 of 30 / 11 of 20, Nano 9 / 12, 2B 10 / 12. Misheard still drops (Parakeet 5 / 8, Nano
  3 / 4, 2B 2 / 2), but Parakeet's word checker and the matcher close most of the gap.
- **Fast speech is where Cohere pulls ahead.** At `say -r 350` (5.9 words a second,
  against 3.3 normally), Parakeet's misheard code words go from 6 / 10 to 14 / 21 and
  prompts wrong with names around from 9 / 11 to 17 / 18. Nano: 3 / 5 → 4 / 6 and
  9 / 12 → 11 / 12. 2B: 2 / 2 → 2 / 5 and 10 / 12 → 10 / 10. Details under "Fast speech".
- **Overall WER drops** (synthetic / holdout, what Morse pastes): Parakeet 13.9 / 20.4,
  Nano 12.0 / 17.2, 2B 9.7 / 15.1.
- **Everyday sentences get worse, almost all from numbers.** Prose WER: Parakeet 3.8%,
  Nano 8.3%, 2B 8.9%. Cohere writes "2 minutes", "-2 degrees", "4.05" where the set expects
  "two minutes". Only one prose miss from Nano wasn't a number ("localhost" for "local
  host"; Parakeet made the same one).
- **Slower on Core ML, faster on MLX.** Transcription per clip (3 s typical), p50 / p90: Parakeet 64 / 96 ms, Nano on
  Core ML 131–135 / 147–155 ms, 2B on Core ML 602 / 630 ms. Release → paste is ~220 ms
  today (0.3.5 scoreboard), so through Core ML Nano would add about 70 ms and 2B about
  540 ms. MLX is faster: Nano 39 / 46 ms (quicker than Parakeet) and 2B 183 / 221 ms, both
  measured from Python; the Swift port wasn't measured.
- **Memory leaks in FluidAudio's Cohere pipeline.** Memory in use grows about 11.7 MB with
  every transcription and never comes back (61 calls: 743 MB; 390 calls: 4 GB). Parakeet
  through the same library stays flat. A dictation app would need this fixed upstream first.
- **No invented words on silence or noise.** All three models wrote nothing on 7 non-speech
  clips, including hiss, hum and keyboard clicks loud enough to pass Morse's silence gate.
- **The ports are faithful.** Nano wrote the same text on all 65 clips through Core ML,
  MLX and Cohere's own transformers code. 2B on Core ML differed from transformers and MLX
  on one clip ("on-change" for `onChange`).

## What the vendor claims, checked

Read from the Hugging Face model cards on 2026-12-08 (`CohereLabs/cohere-transcribe-2.0` at
`48365bd`, `-nano` at `5c711e6`). Not checked: the technical report's own numbers, beyond
the table the cards repeat.

| Claim | What the card says |
|---|---|
| Apache-2.0 weights | Yes, both. Not gated: no account or license click needed to download |
| Open ASR WER 2B 4.39, Nano 5.22, Parakeet TDT 0.6B v3 6.38 | Yes: the 7 public sets, leaderboard v1.18.0 (4 Dec 2026). On all 9 sets: 4.97, 5.77, 6.95 |
| VoiceCodeBench entity match 2B 87.8, Nano 86.6, Parakeet 77.7 | Yes: 87.79, 86.64, 77.67 |
| No native streaming | Yes. vLLM can stream by cutting on pauses; not relevant on a Mac |
| No custom vocabulary | Yes: "free-form text prompts and custom vocabulary lists are not supported" |
| "clean" and "verbatim" | Yes. Verbatim is the default; clean drops fillers and repeated words |
| Mac paths: mlx-audio, GGUF (CrispASR), transformers | Yes, all three listed. Also missing from the claim: FluidAudio, which Morse already uses, added both models on Core ML in 0.18.6 (released 2026-12-08) |
| Short clips: pass the language | The card says auto-detect costs +2.29 points on clips under 3 s for Nano. On our 65 clips, passing English and auto-detect gave identical text |

Morse's Parakeet is not the leaderboard's Parakeet TDT 0.6B v3. It's FluidInference's
`bark-3.0` ("Parakeet Clean"), with the word checker listening for the starter word list.

## How it was measured

`just speech-bench` (Tools/speech-bench, not linked into the app) was extended with:

- `cohere-<nano|2b>-<clean|verbatim>[-auto]`: Cohere on Core ML through FluidAudio 0.18.6's
  `CoherePipeline`, the same library Morse uses for Parakeet. English is passed unless
  `-auto`. Nano is the INT8 encoder + FP16 decoder FluidAudio picks by default; 2B is FP16
  (FluidAudio says its weights don't survive INT8).
- `replay:<json>`, which feeds a run's saved transcripts back through the pipeline, and
  `--names`, which adds the scoreboard's "names around" stage. Used to rescore every model
  after #98 merged.
- `py:cohere-hf-…` (transformers 5.27.0, the reference implementation, fp16 on the GPU)
  and `py:cohere-mlx-…` (mlx-audio 0.6.10, the mlx-community 8-bit builds) in the Python
  worker.
- The scoreboard's split for every clip, at three stages: the model's text as it came
  (raw), after the starter word list and text rules (rules), and after the code-words stage
  (full: what Morse pastes). Same scoring code as `just eval` (`MorseEval.Score`).

The clips are the 65 eval prompts (30 synthetic, 20 holdout, 15 prose) spoken by macOS
`say` in three voices, 1.8–5.6 s long (median 3.0 s). Timings are 5 runs per clip after a
warm-up (3 for the Python runtimes), p50 and p90 over all runs. Each model ran in its own
process, so peak memory is its own. Parakeet's row reproduces the scoreboard's "0.3.6+ code
words" row exactly (13.9 / 20.4, 3.1 / 5.4, 9 / 5, 6 / 10, 14 of 30 / 13 of 20, 3.8), so the
bench scores the way `just scoreboard` does.

Every model file came from a fixed commit and was checked against Hugging Face's size and
SHA-256 for that commit (`research/asr-cohere/fetch.py`): CohereLabs for the original
weights, FluidInference for the Core ML builds, mlx-community for MLX.

## Accuracy

What Morse pastes (full stage). Pairs are synthetic / holdout.

| Model | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose (%) |
|---|---|---|---|---|---|---|
| Parakeet (as the app runs it) | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8 |
| Cohere Nano, Core ML | 12.0 / 17.2 | 4.3 / 4.7 | 12 / 12 | 3 / 5 | 14 of 30 / 13 of 20 | 8.3 |
| Cohere 2B, Core ML | 9.7 / 15.1 | 0.0 / 1.6 | 13 / 13 | 2 / 2 | 13 of 30 / 12 of 20 | 8.9 |
| Nano, MLX (Python) and transformers | same text as Nano on Core ML, clip for clip | | | | | |
| 2B, MLX (Python) and transformers | 9.7 / 14.5 | 0.0 / 1.6 | 13 / 12 | 2 / 2 | 13 of 30 / 11 of 20 | 8.9 |

Nano's rows are the same in clean, verbatim and auto-language mode: the `say` clips have no
"um"s for clean mode to remove, and every clip is plainly English.

With names around, the way `just scoreboard` runs its "names around" column (this repo's
names for synthetic and prose, a web project's screen for holdout). Cohere's rows are its
saved transcripts replayed through main's pipeline (`replay:` in the bench); Parakeet's is
`just eval --project .` and `--nearby`, so its word checker also listened for those names.

| Model | WER (%) | WER outside code words (%) | Written wrong | Misheard | Prompts wrong | Prose WER (%) |
|---|---|---|---|---|---|---|
| Parakeet | 12.5 / 18.3 | 4.3 / 5.4 | 5 / 5 | 5 / 8 | 9 of 30 / 11 of 20 | 3.8 |
| Nano | 12.5 / 16.7 | 5.5 / 4.7 | 8 / 12 | 3 / 4 | 9 of 30 / 12 of 20 | 8.3 |
| 2B (Core ML) | 10.2 / 15.1 | 1.2 / 1.6 | 10 / 13 | 2 / 2 | 10 of 30 / 12 of 20 | 8.9 |
| 2B (MLX, transformers) | 10.2 / 14.5 | 1.2 / 1.6 | 10 / 12 | 2 / 2 | 10 of 30 / 11 of 20 | 8.9 |

Nano's plain-word WER on synthetic rises (4.3% → 5.5%) from one prompt: with names around,
"clipboard restore" became `ClipboardRestore`, a name in this repo.

Before the code-words stage (rules only), the gap is wider, since that stage was built
around Parakeet's mistakes:

| Model | WER (%) | WER outside code words (%) | Written wrong | Misheard | Prompts wrong |
|---|---|---|---|---|---|
| Parakeet | 26.4 / 28.5 | 3.7 / 5.4 | 17 / 10 | 6 / 10 | 20 of 30 / 17 of 20 |
| Nano | 19.9 / 22.0 | 3.7 / 4.7 | 20 / 14 | 3 / 5 | 19 of 30 / 15 of 20 |
| 2B | 17.1 / 20.4 | 0.0 / 1.6 | 20 / 16 | 2 / 2 | 19 of 30 / 14 of 20 |

And the model's text alone, no word list or rules (Parakeet still has its word checker,
which is part of the model step in Morse): Parakeet 52.3 / 52.2, Nano 26.9 / 37.6, 2B
24.5 / 33.9. Cohere already writes `README.md`, `test_pipeline.py` and `localhost:5173`
itself, where Parakeet writes "read me" and "package dot just".

**Where they differ.** Code words Nano got right and Parakeet missed: `ParakeetSpeech`
("ParapetSpeech"), `git diff` ("Git div"), `git stash pop` ("stash art"), `README.md`,
`Dockerfile` ("decre file"), `kubectl get pods -n` ("dash end"), `package.json` ("package
dot just"). Nano's misses that Parakeet got right: `Inserter` ("inserter renum"), `gh pr
create` ("GHPR create"), `pytest` ("PyTest"), `@Published` / `@StateObject` ("add
published", "add state object"), `.gitignore` (".jitignore"), `Content-Type`
("content-type"), `curl -X POST` ("Pearl-X post"). Several of Parakeet's wins come from the
word checker, which listens for the word list; Cohere has nothing like it.

Missed prompts split by cause (full stage):

| Model | Synthetic: only written wrong / some misheard | Holdout: only written wrong / some misheard |
|---|---|---|
| Parakeet | 8 / 6 | 3 / 10 |
| Nano | 11 / 3 | 8 / 5 |
| 2B | 11 / 2 | 10 / 2 |

**Clean mode.** On `evals/cleanup.json`'s 20 messy dictations, Cohere's clean mode removed
every "um", "uh" and "hmm" and most doubled words ("the the", "we we"), as Parakeet Clean
already does; verbatim kept 3–4 fillers. Neither Cohere mode removes corrections ("Scratch
that", "no, Wednesday"); that's still the cleanup model's job. WER against the cleaned text
on those 20: Parakeet 31.4%, Nano clean 36.0%, 2B clean 36.0%, the gap mostly from "$420"
for "four hundred and twenty dollars". On the 20 dictations that need no cleanup, Cohere
was a little better (1.2% against 2.0%).

## Fast speech

Savi reported that "open app model dot swift" said fast comes out differently each time
and the near-miss matcher can't fix it. `research/asr-cohere/fast.py` makes four fast
versions of the synthetic and holdout clips: `say` at 280 and 350 words per minute, and
the normal clips sped up 1.3× and 1.5× with ffmpeg's `atempo`, which keeps the pitch. Normal
`say` here is 3.3 words a second; the fast versions are 4.3 to 5.9. Each model ran once per
clip. Pairs are synthetic / holdout; WER, misheard and written wrong are what Morse pastes,
prompts wrong is with names around.

| Model | Speech (words/s) | WER (%) | Code words misheard | Written wrong | Prompts wrong, names around |
|---|---|---|---|---|---|
| Parakeet | normal (3.3) | 13.9 / 20.4 | 6 / 10 | 9 / 5 | 9 / 11 |
| Parakeet | 1.3× tempo (4.3) | 16.2 / 33.9 | 8 / 15 | 11 / 7 | 10 / 16 |
| Parakeet | `say -r 280` (4.9) | 22.7 / 24.2 | 12 / 18 | 10 / 3 | 14 / 15 |
| Parakeet | 1.5× tempo (5.0) | 19.9 / 30.1 | 11 / 19 | 9 / 2 | 15 / 16 |
| Parakeet | `say -r 350` (5.9) | 34.3 / 40.3 | 14 / 21 | 11 / 7 | 17 / 18 |
| Nano | normal (3.3) | 12.0 / 17.2 | 3 / 5 | 12 / 12 | 9 / 12 |
| Nano | 1.3× tempo (4.3) | 12.0 / 17.2 | 3 / 7 | 13 / 9 | 10 / 13 |
| Nano | `say -r 280` (4.9) | 11.6 / 14.5 | 2 / 6 | 14 / 9 | 10 / 12 |
| Nano | 1.5× tempo (5.0) | 13.0 / 17.7 | 2 / 7 | 14 / 10 | 10 / 14 |
| Nano | `say -r 350` (5.9) | 14.4 / 16.1 | 4 / 6 | 14 / 9 | 11 / 12 |
| 2B | normal (3.3) | 9.7 / 15.1 | 2 / 2 | 13 / 13 | 10 / 12 |
| 2B | 1.3× tempo (4.3) | 10.6 / 14.5 | 1 / 5 | 15 / 10 | 10 / 12 |
| 2B | `say -r 280` (4.9) | 11.1 / 14.0 | 2 / 3 | 14 / 11 | 10 / 11 |
| 2B | 1.5× tempo (5.0) | 11.1 / 17.2 | 1 / 5 | 15 / 12 | 10 / 14 |
| 2B | `say -r 350` (5.9) | 11.6 / 12.9 | 2 / 5 | 14 / 8 | 10 / 10 |

Nano and 2B are the Core ML runs. MLX's rows differ from these by at most two words or one
prompt.

Parakeet's WER more than doubles at the fastest rate, and its misheard code words rise at
every fast rate and more than double at 350. Cohere's WER moves by two or three points and its misheard
count by a few words. The near-miss matcher can't make up the difference for Parakeet:
with names around it still gets 17 of 30 synthetic prompts wrong at 5.9 words a second.

The prompt Savi named, "Open app model dot swift and read the finish function.":

| Speech | Parakeet wrote | Nano wrote | 2B wrote |
|---|---|---|---|
| normal | open app model. swift and read the finish function. | Open app model.swift and read the finish function. | Open appmodel.swift and read the finish function. |
| 1.3× tempo | Open app model. swift data read the finish function. | Open appmodel.swift and read the finish function. | same as normal |
| `say -r 280` | Open app model. swift data read the finish function. | same as normal | same |
| 1.5× tempo | Open app model. swift and read the finish function. | same as normal | same |
| `say -r 350` | Open up model. swift data read the finish function. | same as normal | same |

Parakeet's version changes with the rate ("and" → "data", "app" → "up"), and at 350 Morse
pastes "Open up model. SwiftData read…". Cohere's barely changes. One gap shows on the
Morse side: when Cohere writes `appmodel.swift` as one lowercase word (2B always, Nano at
1.3×), Morse pastes `Appmodel.swift`, not `AppModel.swift`, even with the repo's names
around. That's a fix for the near-miss matcher, whatever engine runs.

`say` is deterministic, so this measures speaking rate, not run-to-run variation: the same
clip gives the same text every time with every model here. Savi's "differently each time"
is real speech varying between takes, which `say` can't reproduce.

## Speed, memory, size

Transcription time is from handing the clip over to getting text back, which is all of
release → text for a batch model. Parakeet ran first and again last; the second run gave
68 / 102 ms, so the Mac's load moved timings by a few ms over the session.

| Model | Runtime | p50 (ms) | p90 (ms) | First load, ever (s) | Later loads (ms) | Peak memory | Download |
|---|---|---|---|---|---|---|---|
| Parakeet | Core ML (FluidAudio) | 64 | 96 | – | 540–640 | 472 MB | 440 MB + 98 MB word checker |
| Nano | Core ML (FluidAudio) | 131–135 | 147–155 | 15.8 | 140–160 | grows 11.7 MB per call | 530 MB |
| 2B | Core ML (FluidAudio) | 602 | 630 | 14.8 | 230 | grows the same way | 4.25 GB |
| Nano | transformers, GPU | 87 | 109 | – | ~2,900 (Python) | 2.4 GB | 930 MB |
| Nano | MLX 8-bit, GPU (Python) | 39 | 46 | – | ~1,200 (Python) | 1.4 GB, flat | 568 MB |
| 2B | transformers, GPU | 165 | 191 | – | ~5,300 (Python) | 9.5 GB | 4.3 GB |
| 2B | MLX 8-bit, GPU (Python) | 183 | 221 | – | ~900 (Python) | 3.6 GB | 2.57 GB |

- **Why Core ML Nano is slower than transformers:** FluidAudio pads every clip to the
  model's full 35 s window and runs the encoder over all of it; transformers runs only the
  3 s that's there. A Core ML export with a shorter or flexible window could close some of
  that gap. We found no such export on Hugging Face; that's a guess, not a measurement.
- **First load ever** is Core ML compiling the model for this Mac's Neural Engine, once per
  install (and again after a macOS update). Parakeet pays the same; its figure wasn't
  measured here because it was compiled long ago. Later loads don't include ADR 0014's hash
  check, which adds 0.2–0.4 s per model.
- **The leak:** memory in use after N transcriptions of 3 s clips, Nano on Core ML: 21 calls
  276 MB, 61 calls 743 MB, 390 calls about 4 GB (2B: about 4.8 GB after 390). Parakeet: 309
  MB in use after 61. It's in FluidAudio 0.18.6's `CoherePipeline` as called from Swift's async
  code; the 0.18.6 notes say they wrapped predictions in autorelease pools, so it may be
  something else. Not reported upstream yet.
- **MLX doesn't leak:** the MLX worker's peak stayed at 943, 987 and 958 MB after 21, 61
  and 121 calls. Its timings swing more on a busy Mac, though: three short reruns of Nano
  gave p50s of 60, 170 and 54 ms while other sessions were building.
- **Peak memory for Core ML** in the table is the leak, not the model. After 8 calls, Nano's
  whole process was 72 MB and 2B's 229 MB.

## Silence and noise

Seven 3 s clips (`research/asr-cohere/noise.py`): digital silence, white noise below and
above Morse's silence gate (RMS 0.001, 0.005, 0.03), 60 Hz hum, low rumble, keyboard-like
clicks. Each was fed straight to the model, skipping the gate. Every model wrote nothing on
every clip: Parakeet, and Nano and 2B on Core ML, MLX and transformers. The
card's HushBench figure (0.61% of non-speech clips get any output for Nano, 0.00% for 2B)
fits. Morse's rule that silence never reaches a model stays either way.

## What adopting it would take

**Runtime.** Three ways onto a Mac, all checked to exist:

| Path | What it is | New dependencies | Measured here |
|---|---|---|---|
| Core ML through FluidAudio | `CoherePipeline`, FluidAudio 0.18.6 | None: bump FluidAudio 0.18.4 → 0.18.6 (Apache-2.0) | Yes |
| MLX | mlx-audio's Python port, measured; for the app it'd be `mlx-audio-swift` (Neywa-Labs, MIT, has `CohereTranscribe2`) on `mlx-swift` (MIT) | mlx-swift, mlx-audio-swift, their Swift deps; Metal GPU only | Python version only |
| GGUF | CrispASR (MIT, C++ on ggml, Metal) | A C++ library built and wrapped for Swift | No |

Core ML through FluidAudio is the cheapest: no new dependency, the models load and run the
same way Parakeet's do, and the Neural Engine keeps the GPU free.

**The speech engine seam.** A `CohereSpeech` in `MorseSpeech` behind `SpeechToText`,
`transcribe(_:)` only. `transcribe(_:words:)` and `prepare(words:)` would do nothing: Cohere
can't be steered toward a word list, so the word list only works as text replacements after
it. `SpeechModel` gets entries for Nano (and 2B, if offered); the app imports no vendor
module, as now. Clips over 35 s need FluidAudio's `transcribeLong`, which cuts at pauses.

**Pinning (ADR 0014).** FluidAudio's downloader already knows both repos
(`Repo.cohereTranscribe2NanoCoreml`, `.cohereTranscribe2Coreml`), so the existing
mechanism applies: pin `FluidInference/cohere-transcribe-2.0-nano-coreml` (measured at
`98f452ae`) and `-2.0-coreml` (`ac0591f6`), run `scripts/pin-models.py`, ship the hashes.
One catch: the Core ML card says the files FluidAudio 0.18.6 loads decode garbage on some
Neural Engines (reported on an M2 Pro) and newer `_v3` / `_v4` files fix it; 0.18.6 still
loads the old names. They worked on this M4 Pro. A release would want the fixed files,
which means a FluidAudio version that loads them, and a test on an M1/M2.

**Streaming.** Morse doesn't need it for how it works today. Hold-to-talk and tap-to-talk
both transcribe after the key is released, and Parakeet runs that way in Morse now. The
wake word (ADR 0018) ends on a pause, also batch. Streaming would only matter for showing
words while you talk, which no Morse surface does.

**What else changes.** Cohere writes numbers as digits ("2 minutes", "$420"). Either the
prose set's expectations change, or a rule writes small numbers out in prose places. And
the code-words stage and rules would need a pass on Cohere's style (`PyTest`, `content-type`,
"add published"), measured with `just eval` the same way #91 was.

## In the app, through MLX in Swift (ADR 0030)

Savi picked option 3 of ADR 0021. Nano now runs in Morse itself as `CohereSpeech`, on
`mlx-audio-swift` 0.2.2 and `mlx-swift` 0.33.1, with the 8-bit MLX weights downloaded by
Morse at a pinned commit. Measured on the same Mac mini, other sessions sharing it:

| | Parakeet Clean | Cohere Nano, MLX in Swift |
|---|---|---|
| Transcribe a 5 s clip, 20 runs (p50 / p95) | 64 / 99 ms | 63 / 64 ms |
| Model open: hashes checked, warmed up | 638 ms | 962–1,059 ms |
| First GPU call on a fresh install | – | about 3.8 s (Metal compiles its shaders once; the warm-up in the open pays it) |
| Memory over 300 dictations | flat | flat: 0.000 MB more per dictation |
| Memory with the model loaded | – | about 660 MB more, back within ~2 s of switching away |

MLX's buffer cache is capped at 128 MB: the same speed as no cap, where no cache at all
made each call twice as slow. Swift was faster than the Python port measured above (39 /
46 ms on 3 s clips there, 63 / 64 ms on 5 s clips here) once warm.

Nano writes numbers as digits and some code as words run together. A style step
(`TextRules.cohere`) puts it back into Parakeet's form before the other stages, and the
word list now matches a listed phrase written as one word ("PyTest", "appmodel.swift") or
glued onto the word before it ("OpenStatusView.swift"). With those, `just scoreboard`:

| | Parakeet | Nano |
|---|---|---|
| WER, synthetic / holdout | 13.9 / 20.4% | 11.1 / 16.1% |
| WER outside code words | 3.1 / 5.4% | 4.3 / 4.7% |
| Code words misheard | 6 / 10 | 3 / 5 |
| Prose WER | 3.8% | 1.9% |
| Fast file names wrong, names around | 3 of 14 | 4 of 14 |

Nano's four fast misses are words it heard differently ("clock code.swift" for
ClaudeCode.swift, "near Mrs. Dot Swift", "PillPanel.width") or ran together
("debugkey monitor.swift"); which ones change with the voice.

## Not done

- Savi's own voice. Every number here is `say` audio, clean and accent-free. The mishearing
  gain is the claim most worth checking with `just record-evals` recordings.
- GGUF (CrispASR) wasn't run: it means building a C++ project or running a downloaded
  binary, and it wouldn't change the picture unless it beats Core ML on speed.
- Fast speech is `say` and time-stretched `say`. A person talking fast also slurs and
  drops sounds, which neither does.
- The leak wasn't chased into FluidAudio or reported there.
- Live release → paste with Nano picked (`just live-test`) wasn't measured; the in-app
  numbers above are from the pipeline without the app around it.

## Rerun

```bash
python3 -I research/asr-cohere/fetch.py coreml-nano coreml-2b hf-nano hf-2b mlx-nano mlx-2b
```

```bash
research/asr-cohere/run.sh
```

The Python runtimes need the venv: `python3 -m venv Tools/speech-bench/python/.venv`, then
`pip install -r Tools/speech-bench/python/requirements.txt`. Results land in
`.build/cohere-runs/`; `research/asr-cohere/summarize.py` prints the tables.
