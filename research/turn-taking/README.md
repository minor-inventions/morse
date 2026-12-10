# Turn-taking bench

How long an assistant turn takes after the user stops talking, stage by stage, and how
well a woken question's end is heard. Prerecorded audio only: `say` speaks the clips over a
real room's hum (the wake word's `idle-room.wav`), plus LibriSpeech test-clean for real
voices. No microphone, no permission prompts, no brain calls, nothing of Savi's sent anywhere.
Behind ADR 0035 (`docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md`).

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
`pauseAfter` marks the words before it). Each starts with "Hey Jarvis" and stops by itself
2.5 s after the last word, so the clip holds his real pause and room. The clips stay in
`~/Library/Application Support/Morse/Recordings/questions/`.

`mine` replays them through the wake word, `DictationEnd`, Smart Turn and the open-end words
at every ending in a sweep (threshold 0.3–0.9, end pause 0.3–0.8 s, with and without the
open-end words; `TURN_ONLY` narrows it) and prints, per ending:

- **Finished questions ended early**: ended on Smart Turn's word, not the 2 s pause.
- **Last word → end**, median and p90, on finished questions.
- **Thinking pause cut off**: the turn ended inside the pause. Any finished question that
  ended before his last word is counted too.
- **Whole wait (estimate)**: last word → end, plus end → first sound from each of his real
  turns in `turns.jsonl` (`just turn-times`), every pair; or `TURN_AFTER=<seconds>`. It
  assumes the two are independent and ignores the early start; `just turn-times` on real
  turns is the final word on the bar (median ≤ 1.4 s, p90 ≤ 2.2 s).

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
| `MORSE_LIBRISPEECH` | LibriSpeech `test-clean` folder | the wake word worktree's `.data` |
| `MORSE_ROOM_WAV` | Room hum, 16 kHz | the wake word's `idle-room.wav`, else quiet noise |
| `TURN_TTFT` | Stand-in brain: seconds to the first token on a warm connection | 0.8 (OpenAI cleanup logs: 0.75–0.85) |
| `TURN_CPS` | Stand-in brain: characters a second after that | 240 |
| `TURN_SCREEN` | Stand-in look at the screen: Accessibility plus a picture | 0.2 (AX 2–106 ms, picture 90–230 ms, docs/research/assistant.md) |
| `TURN_COLD` | Extra for a cold connection | from `connect`'s last run |
| `TURN_THRESHOLD`, `TURN_PAUSE`, `TURN_UNGUARDED` | The ending `turns` uses | 0.7, 0.6 s, with open-end words |
| `TURN_ONLY` | Endings for `detect` and `mine`: `0.7g0.6,0.5@0.4` (threshold, `g` with open-end words or `@` without, end pause) | the full sweep |
| `TURN_MINE` | Folder of recorded questions for `mine` | Application Support's |
| `TURN_AFTER` | Seconds from the end to the first sound, for `mine`'s whole-wait estimate | from `turns.jsonl` |

What's real in `turns`: the wake word detector, the app's `DictationEnd`, Smart Turn,
Parakeet (each transcription timed), `SpokenEdges` and `Route`, the sentence cutter,
Kokoro (each first piece synthesized and timed) and a muted `Speaker` (opened per answer,
as the app does). What's a stand-in: the brain's timing, the cold connection's extra and
the screen read, each from a measured number above. The brain prompt's "lead with a short
sentence" can't be measured without a real brain and isn't counted.

`say` voices drop their pitch at every pause, so a fragment ("what's the difference
between…") sounds finished to an audio model in a way a person's trailing voice doesn't.
The paused clips are a harder test than real speech; LibriSpeech is real people reading, where
an utterance can hold several sentences, so "ended before the reading did" there counts some
endings a person would also take as a turn.
