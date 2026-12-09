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
.build/release/turn-bench turns         # every stage, today and after each change
.build/release/turn-bench transcripts   # the transcript made in the pause vs the one made at the end
.build/release/turn-bench probe         # Smart Turn's score at each pause of a few clips
```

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
