# Turn-taking bench

How long an assistant turn takes after the user stops talking, stage by stage, and how
well a hands-free question's end is heard (the assistant's key tapped). Prerecorded audio
only: `say` speaks the clips over a real room's hum (the old wake-word research's
`idle-room.wav`), plus LibriSpeech test-clean for real voices. No microphone, no permission
prompts, no brain calls, nothing of Savi's sent anywhere.

Until 2026-12-16 the bench replayed questions started by a wake word, so every result below
dated before then began each turn just after the wake phrase was heard. Morse dropped the
wake word that day; the bench now starts each turn where the assistant's key would be tapped,
0.3 s before the speech, and still measures the room before it, so the quietest-slice floors
it sweeps take effect (after a key the app itself keeps `Audio.quiet`). Questions recorded
for `mine` before that date start with the old wake phrase; it only adds speech before the
question.

```bash
cd research/turn-taking
swift build -c release --force-resolved-versions
.build/release/turn-bench connect       # cold vs warm connection to api.openai.com (a HEAD, no key)
.build/release/turn-bench detect        # end-of-turn rules: how soon, and how often they cut a question off
.build/release/turn-bench mine          # the same, on Savi's own recorded questions, many more settings
.build/release/turn-bench turns         # every stage, today and after each change
.build/release/turn-bench transcripts   # the transcript made in the pause vs the one made at the end
.build/release/turn-bench probe         # Smart Turn's score at each pause of a few clips
```

## On Savi's own voice: `mine`

`just record-evals` (part 2) records `evals/questions-mine.json`: 30 finished questions about
a screen and 10 with a thinking pause inside ("how do I… get this into the other doc?",
`pauseAfter` marks the words before it). Each stops by itself 2.5 s after the last word, so the clip holds his real pause and room. The clips stay in
`~/Library/Application Support/Morse/Recordings/questions/`.

`mine` replays them through `DictationEnd`, Smart Turn and the open-end words
at every ending in a sweep (123 of them: threshold 0.3–0.9, end pause 0.3–0.8 s, with and
without the open-end words, and the quietest slice that counts as talking at 0.01, 0.006 and
0.004; `TURN_ONLY` narrows it) and prints, per ending:

- **Finished questions ended early**: ended on the model's word, not the 2 s pause.
- **Last word → end**, median and p90, on finished questions, from the last word as
  `DictationEnd` hears it (what `just turn-times` measures from).
- **Cut off**: the turn ended before his last sound, and Parakeet, run on the turn and on
  the whole take, hears the take's last word only in the take. Counted apart for the
  thinking pauses and for finished questions.
- **Whole wait (estimate)**: last word → end, plus end → first sound from each of his real
  turns in `turns.jsonl` (`just turn-times`), every pair; `TURN_AFTER=<seconds>`; or, with
  neither, 1.08 s, the measured steps after the end in `docs/research/assistant-latency.md`
  (brain's first words 1,168 ms less the smaller picture's 360, 180 ms to a piece to speak,
  Fish's 93). It assumes the two are independent. **With the early start**: the question
  goes out when the model first says "finished" in the last pause, so the rest runs from
  there, and the answer plays no sooner than the end. `just turn-times` on real turns is the
  final word on the bar (median ≤ 1.4 s, p90 ≤ 2.2 s).

Other models, on the same pauses: `TURN_DUMP=<folder> turn-bench mine` saves every window
Smart Turn would be asked about (up to 8 s, ending 0.2 s into each pause, at all three
floors); `score/score_windows.py <folder> <scores.json> sava haku` scores them with Inworld
SAVA and Haku Machiwake (Apache-2.0, from saviii/morse#141's bake-off; `python3.12 -m venv
score/.venv && score/.venv/bin/pip install -r score/requirements.txt`; weights from Hugging
Face, nothing sent); `TURN_SCORES=<scores.json> TURN_MODEL=sava turn-bench mine` replays the
listening with those scores in Smart Turn's place, 40 ms an answer (`TURN_SCORE_MS`). The
windows are Savi's voice: keep them in a scratch folder and delete them after.

### What his voice showed (2026-12-10)

All tables: `results/mine-runs.md`; JSON in `results/mine*.json`. 39 clips (one take has no
speech in it), 29 finished and 10 with a thinking pause.

1. **His mic is quiet, and that cost more than the model.** His speech is mostly 0.01–0.03
   RMS and his last words ("font size", "branch", "variable") 0.005–0.008, under the 0.01
   that counted as talking. The pause began under the last word, Smart Turn heard a finished
   question, and the turn ended on top of it: at the shipped setting, **5 of 29 finished
   questions lost their last words** ("where do I change the… [font size]"), and Smart Turn,
   hearing a window that stopped mid-word, called only 13 of 29 finished. Counting talking
   from 0.004 (twice the room still wins in a noisy one) fixes both.
2. **The shipped setting now:** Smart Turn ≥ 0.9, open-end words, end at 0.6 s, talking from
   0.004. (That floor applied to woken questions, the only ones whose room was measured; since
   the wake word went on 2026-12-16, the app's key-started questions count talking from 0.01.)

   | On his 39 questions | Finished, ended early | Finished, cut off | Thinking pause cut off | Whole wait, median / p90 | With the early start |
   |---|---|---|---|---|---|
   | 2 s pause only | 0 / 29 | 0 / 29 | 0 / 10 | 3,080 / 3,080 ms | same |
   | Before: ≥ 0.7, open-end words, 0.6 s, from 0.01 | 13 / 29 | 5 / 29 | 1 / 10 | 1,680 / 3,080 ms | 1,380 / 3,080 ms |
   | ≥ 0.7, open-end words, 0.6 s, from 0.004 | 28 / 29 | 0 / 29 | 3 / 10 | 1,680 / 1,680 ms | 1,380 / 1,380 ms |
   | **Now: ≥ 0.9, open-end words, 0.6 s, from 0.004** | **27 / 29** | **0 / 29** | **2 / 10** | **1,680 / 1,680 ms** | **1,380 / 1,380 ms** |
   | ≥ 0.9, open-end words, 0.4 s, from 0.004 | 27 / 29 | 0 / 29 | 2 / 10 | 1,480 / 1,480 ms | 1,380 / 1,380 ms |

   The cut-off check leans toward missing a cut rather than inventing one: his last word
   must be in a stretch of at least 0.3 s, a word repeated at the end can hide a cut, and
   Parakeet may finish a clipped word. So "0 / 29" is a floor, not a guarantee; before and
   after are measured the same way, so the comparison holds. After the key, where the room
   isn't measured, talking still counts from 0.01 (a hum could keep the turn open otherwise),
   so the key path isn't covered by this tuning.

   The two thinking pauses still cut end on something that sounds finished: "if I click
   this." and "what's this? Wait." No Smart Turn setting that ends any question early cuts
   fewer than 2 without losing finished questions' last words. The bar (median ≤ 1.4 s, p90
   ≤ 2.2 s) is met with the early start, which is on by default since 2026-12-10 (ADR 0035's
   note): 1.38 s, median and p90. Off, the median is 1.68 s at 0.6 s and 1.48 s at 0.4 s. 0.4 s isn't shipped: it cut no more of his pauses, but on read speech 0.5 s
   cut 68 of 300 LibriSpeech passages against 43 at 0.6 (ADR 0035), and LibriSpeech wasn't
   on this Mac to check again.
3. **On `say` voices, the new floor changes nothing at 0.7** (4 of 124 paused questions cut
   either way), and 0.9 cuts 1 of 124 but sends more finished ones to the 2 s pause (p90
   2,000 ms, against 600). No LibriSpeech or room hum on this Mac for this run.
4. **SAVA and Haku, on the same pauses, from 0.004** (best setting at each number of
   thinking pauses cut, no finished question cut):

   | Thinking pauses cut | Smart Turn | Inworld SAVA | Haku Machiwake |
   |---|---|---|---|
   | 0 / 10 | none ends any early | 18 / 29 early (≥ 0.8) | **23 / 29 early** (≥ 0.5) |
   | 1 / 10 | none | 19 / 29 (≥ 0.7) | 22 / 29, 1 finished cut |
   | 2 / 10 | **27 / 29** (≥ 0.9) | none | **27 / 29** (≥ 0.3) |
   | 3 / 10 | 28 / 29 (≥ 0.7) | 29 / 29 (≥ 0.3) | none |

   At the old floor, all three do badly (SAVA 6–7 of 29 early, Haku 4–9). SAVA, far ahead on
   #141's synthetic questions, isn't ahead on his voice: it scores his finished questions
   low. Haku is the one that ends most of his questions early without cutting a thinking
   pause, but with 10 such clips, one clip is 10 points. Neither is a clear enough win to
   swap a model for on this evidence.

To try it before anyone has recorded: `turn-bench fake-mine <folder>` saves the question set
in a `say` voice (`TURN_VOICE`) the way the recorder would, and `TURN_MINE=<folder>
turn-bench mine` reads from there. Numbers only go in `results/mine.json`.

## Results and settings

Results land in `results/` as JSON. Clips are cached in `.data/` (not committed: audio never
goes in git). Environment:

| Variable | What | Default |
|---|---|---|
| `TURN_VOICES` | How many `say` voices (of 8) | all for `detect`, 3 for `turns` |
| `TURN_LIBRI` | LibriSpeech sentences in `detect` | 300 |
| `MORSE_LIBRISPEECH` | LibriSpeech `test-clean` folder | the old wake-word worktree's `.data` |
| `MORSE_ROOM_WAV` | Room hum, 16 kHz | the old wake-word research's `idle-room.wav`, else quiet noise |
| `TURN_TTFT` | Stand-in brain: seconds to the first token on a warm connection | 0.8 (OpenAI cleanup logs: 0.75–0.85) |
| `TURN_CPS` | Stand-in brain: characters a second after that | 240 |
| `TURN_SCREEN` | Stand-in look at the screen: Accessibility plus a picture | 0.2 (AX 2–106 ms, picture 90–230 ms, docs/research/assistant.md) |
| `TURN_COLD` | Extra for a cold connection | from `connect`'s last run |
| `TURN_THRESHOLD`, `TURN_PAUSE`, `TURN_UNGUARDED` | The ending `turns` uses | 0.9, 0.6 s, with open-end words |
| `TURN_ONLY` | Endings for `detect` and `mine`: `0.9g0.6,0.5@0.4f0.01` (threshold, `g` with open-end words or `@` without, end pause, optionally `f` and the quietest slice that counts as talking) | the full sweep |
| `TURN_MINE` | Folder of recorded questions for `mine` | Application Support's |
| `TURN_AFTER` | Seconds from the end to the first sound, for `mine`'s whole-wait estimate | from `turns.jsonl`, else 1.08 |
| `TURN_DUMP` | Folder to save each window the model hears, for `score/` | off |
| `TURN_SCORES`, `TURN_MODEL`, `TURN_SCORE_MS` | Another model's scores in Smart Turn's place: the file, `sava` or `haku`, ms an answer | off, `sava`, 40 |

What's real in `turns`: the app's `DictationEnd`, Smart Turn, Parakeet (each transcription
timed), the sentence cutter,
Kokoro (each first piece synthesized and timed) and a muted `Speaker` (opened per answer,
as the app does). What's a stand-in: the brain's timing, the cold connection's extra and
the screen read, each from a measured number above. The brain prompt's "lead with a short
sentence" can't be measured without a real brain and isn't counted.

`say` voices drop their pitch at every pause, so a fragment ("what's the difference
between…") sounds finished to an audio model in a way a person's trailing voice doesn't.
The paused clips are a harder test than real speech; LibriSpeech is real people reading, where
an utterance can hold several sentences, so "ended before the reading did" there counts some
endings a person would also take as a turn.
