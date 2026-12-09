# Multi-turn research

Behind ADR 0040 and `docs/research/multi-turn.md`.

`bargein.py` measures barge-in on recorded audio only: Morse's answers (`say`, voices Flo and
Reed) through a simulated laptop speaker, room and mic, with no canceller, a linear echo
canceller, and one with residual-echo suppression; then three detectors (Morse's loudness rule,
an echo-gated version of it, and the bundled "hey Jarvis" wake word). No microphone is opened,
nothing is sent anywhere, and nothing of Savi's is used.

```bash
PY=~/morse/.claude/worktrees/wake-word-0c2322/research/wake-word/livekit/.venv/bin/python
$PY research/multi-turn/bargein.py quick   # 6 answers, about 2 minutes
$PY research/multi-turn/bargein.py         # 24 answers, about 8 minutes
```

The venv needs numpy, scipy, soundfile, onnxruntime and `livekit-wakeword`; the wake word's
model and room hum come from the wake-word worktree's `.data` (`MORSE_WAKE_DATA` to point
elsewhere). `MORSE_DRIVE` sets how hard the simulated speaker distorts (0.8 by default).
`bargein.py selfwake` plays answers in which Morse says the wake phrase, the name, or near
misses, and counts self-wakes (`results/selfwake.json`); `thresholds.py` sweeps the wake
threshold for self-wakes against real interruptions (`results/selfwake-thresholds.json`).

Results land in `results/`; generated clips in `.data/` (not committed).

Not measured: Apple's voice processing (it can't run on files; hand test 3 in the research),
real rooms, real voices, and the Mac mini's separate mic and speakers.
