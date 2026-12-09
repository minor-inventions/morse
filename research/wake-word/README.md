# Wake-word measurements

Research only. Nothing here is built into the app, and nothing here opens the microphone:
every number comes from prerecorded audio. What it found: `docs/research/wake-word.md`.
The decision it feeds: `docs/adr/0018-wake-word.md`.

Everything downloaded or generated goes in `.data/` (gitignored, about 2 GB). Audio never
goes in the repo.

## Rerun

```bash
research/wake-word/get-data.sh
```
Sets up the venv (`requirements.txt`), and downloads LibriSpeech test-clean and dev-clean
(CC BY 4.0), the sherpa-onnx English keyword model, LiveKit's "hey jarvis" model and
openWakeWord's models, all from the projects' own release pages. No keys, no accounts.

```bash
PY=research/wake-word/.venv/bin/python
$PY -I research/wake-word/make_testset.py            # say voices -> .data/testset (~14 min)
$PY -I research/wake-word/make_testset.py --jarvis   # "Hey Jarvis" clips for the control rows
$PY -I research/wake-word/bench.py prep              # LibriSpeech chapters -> 16 kHz streams
$PY -I research/wake-word/train_oww.py               # the small openWakeWord heads (~6 min)
```

Detectors (each writes `.data/results/<name>.json`; a few minutes each, they can run at once):

```bash
for d in oww-hey oww-morse oww-jarvis lk-hey_jarvis \
         sherpa-hey-0.25-1.0 sherpa-heyv-0.1-2.0 sherpa-morse-0.25-1.0 sherpa-morsev-0.1-2.0; do
    $PY -I research/wake-word/bench.py run $d
done
cd research/wake-word/parakeet && swift build -c release
.build/release/wake-parakeet run                          # Parakeet listening (~30 min)
MORSE_WAKE_BOOST=1 .build/release/wake-parakeet run       # with "Morse" on the word list
.build/release/wake-parakeet verify oww-hey               # Parakeet as a second stage
```

Real-time CPU, energy and wakeups (5 min quiet room + 5 min speech each; run when the Mac
is otherwise quiet):

```bash
$PY -I research/wake-word/bench.py live sherpa-heyv-0.1-2.0 300
$PY -I research/wake-word/bench.py live lk-hey_jarvis 300
$PY -I research/wake-word/bench.py live oww-jarvis 300
research/wake-word/parakeet/.build/release/wake-parakeet live 300
```

Tables, and how dictation might end:

```bash
$PY -I research/wake-word/bench.py score 0.5 0.9 0.97
$PY -I research/wake-word/pauses.py
```

`apple/apple-wake.swift` runs Apple's SpeechAnalyzer over the same clips. It wasn't run
here (it might show a Speech Recognition prompt); its header says how to run it.

## Files

| File | What |
|---|---|
| `make_testset.py` | The test set: "Hey Morse", "Morse" and 20 near-misses in 28 `say` voices, 3 speeds, 4 noise conditions; voices split into test and train |
| `bench.py` | The Python detectors (openWakeWord, LiveKit WakeWord, sherpa-onnx), `run`, `cpu`, `live` |
| `score.py` | Miss rate, near-miss accepts, false accepts per hour, latency, CPU tables |
| `train_oww.py` | A small "hey Morse" head on openWakeWord's embeddings, trained on the train voices |
| `pauses.py` | Pauses inside LibriSpeech sentences, and how often stop words come up in speech |
| `parakeet/` | Swift: Parakeet (through `MorseSpeech`) plus Silero VAD as a listener, and as a second-stage check |
| `apple/` | Swift: SpeechAnalyzer over the clips, for Savi to run |
