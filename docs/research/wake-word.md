# Wake word: saying "hey Morse" instead of pressing the key

Morse dropped the wake word on 2026-12-16: it uses push-to-talk. This page is kept as history.

Research and measurements: 2026-12-08, on Savi's Mac mini (Apple M4 Pro, 24 GB, macOS 26.6).
Prerecorded audio only: the microphone was never opened. Vendor pages and repos were read
the same day; anything not confirmed on an official page is marked **(unverified)**.
Proposed decision: [ADR 0018](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0018-wake-word.md). The scripts that measured it,
`research/wake-word/`, went with the wake word; git history has them.

## Summary

- **Nothing measured here is ready to ship for "hey Morse"**, but one family is close: a
  small model trained on the phrase. The options that need no training can't hear "Morse"
  reliably, because it's a rare word for a speech model.
- **No training needed, not good enough.** The sherpa-onnx keyword spotter misses 39% of
  "Hey Morse" (31% even with no noise), and fires on "hey Morris" or "hey Maurice" about half
  the time. Morse's own Parakeet, listening all the time, misses 70%: it hears "hey more",
  "hey moss", "hey Morris". With "Morse" on its word list it misses 26%, but then it turns
  "hey Morris" into "hey Morse" 81% of the time and wakes 3.7 times an hour on audiobooks.
- **Trained on the phrase, even cheaply, it's much better.** A small openWakeWord model we
  trained in 6 minutes from 15 `say` voices misses 11% with 2 false wakes an hour on
  audiobooks, or 15% at 0.7 an hour with a stricter setting. It fires within 0.1 s of the
  end of the phrase. Adding Parakeet as a second check gets false wakes to zero in 5.4 hours,
  but the misses go up to 34%.
- **A properly trained model** (each project's own recipe, tested on its stock phrase in the same
  voices and noise): openWakeWord's misses 9% with no false wakes and no near-miss accepts.
  LiveKit's misses 33%, oddly worst with no noise (61%), also with no false wakes. LiveKit's
  own benchmark says the reverse (89% caught against openWakeWord's 46%). Neither was tested
  on a real voice.
- **Licenses decide more than the numbers.** Porcupine needs a Picovoice business account per
  developer and a key checked against it: out. openWakeWord's shipped models and official training
  data are non-commercial. LiveKit WakeWord is Apache-2.0 for code *and* weights and has a
  Swift package, but training a new phrase sends text-to-speech requests through a LiveKit
  Cloud account (once, by us; users never talk to LiveKit). sherpa-onnx's model has no stated
  license.
- **Cost of listening**: 3–9% of one CPU core and 8–34 mW for the small detectors on an
  otherwise idle Mac, about 10 wakeups a second; Morse idles at 0.2% today. Parakeet
  listening costs almost nothing in a quiet room (0.7%, its voice detector only) but 12% of
  a core and 57 mW of CPU energy while people talk nearby, before counting its Neural Engine
  and GPU work. The microphone's own cost wasn't measured. The orange mic dot stays on the whole time; that
  can't be avoided.
- **"Hey Morse", not "Morse"**: "Morse" alone fires whenever someone says "Morse code" (that's
  the word), and the trained model also fired on "more" 38% of the time and "remorse" 27%.
- **Ending hands-free dictation**: a pause of 1.5 s or more cut short 0.2% of sentences in
  read speech (1.0 s: 2.6%); "done" is too common a word to honour anywhere (4.4 times an
  hour) but ends only 2 of 2,620 sentences.

---

## The options

| | openWakeWord | LiveKit WakeWord | sherpa-onnx keyword spotter | Picovoice Porcupine | Apple SpeechAnalyzer | Morse's own Parakeet |
|---|---|---|---|---|---|---|
| What it is | Small model per phrase on a shared speech front end | Small streaming model per phrase | Speech recognizer that only looks for the phrases you list | Commercial wake-word engine | macOS 26 on-device transcription | The speech model Morse already runs, plus a voice detector |
| Version read | 0.6.0 (Feb 2024; last commit Dec 2025) | 2.1.4 (2026-12-01) | 2.0.3 (2026-11-22) | 4.0 | macOS 26.6 | FluidAudio 0.18.4, as pinned |
| Code license | Apache-2.0 | Apache-2.0 | Apache-2.0 | SDK Apache-2.0; engine and models proprietary | Apple system framework | Apache-2.0 (FluidAudio) |
| Model license | Shipped models CC BY-NC-SA 4.0 (non-commercial). The official training negatives are CC BY-NC-SA too | Apache-2.0, weights included (release NOTICE) | **Not stated**. Trained on GigaSpeech, whose terms are non-commercial research; the card says derived models "may be eligible" for commercial use | Proprietary | Apple's, downloaded and managed by macOS | Parakeet as today; Silero VAD MIT |
| "hey Morse" needs | Training | Training | Nothing: the phrase is typed in | Training in Picovoice Console | Nothing | Nothing |
| How training works | Official recipe: ~100k Piper TTS clips and 17 GB of negative features, Linux/Colab, ~94 min on a datacenter GPU (LiveKit's measurement). We trained a small version on this Mac in 6 min (below) | `livekit-wakeword setup` + `train`. Generates ~2,800 clips through LiveKit Inference TTS, so it **needs a LiveKit Cloud project**. ~1 h on an M4 Pro (their figure); ~4 GB download | — | In the browser, on Picovoice's site | — | — |
| Account or key to use it | No | No (only to train) | No | **Yes**: AccessKey per developer (FAQ: it "verifies that your usage is within the limits of your account"); checked online at every start per a forum report **(unverified)**; no personal or non-commercial plan exists | No | No |
| Talks to the network while listening | No | No | No | Key check (see above) | No (model assets come from Apple through macOS) | No |
| Swift on macOS | No port; would run through ONNX Runtime | Official Swift package, macOS 14+ (ONNX Runtime) | Official Swift package and xcframework | Swift package is iOS-only; C library has macOS arm64 | Native | Native, already in the app |
| Size on disk | 2.4 MB shared + ~1 MB per phrase | 7.4 MB per phrase | 5 MB (int8) | ~1–2 MB **(unverified)** | System assets | +1 MB (VAD); Parakeet is already there |
| Measured here | Yes | Engine yes; "hey Morse" no (training needs an account) | Yes | No (needs an account and key) | No (see below) | Yes |

**Porcupine** was ruled out for use, not just left unmeasured: it needs an AccessKey from a
Picovoice account for every developer, checked against that account (online at every start,
per a forum report, **unverified**), and its FAQ
says there are "no dedicated free or paid plans for personal or non-commercial use".
Usage is billed per active device per 30 days. An MIT app whose users each need a Picovoice
business account doesn't work. Picovoice's own benchmark (their numbers, their test) puts
Porcupine at a 2.7% miss rate at one false alarm per 10 hours. A Home Assistant forum
thread reports the old free tier ended 2026-06-30 **(unverified)**.

**Apple** has no keyword-spotting API. Using it means transcribing all the time and searching
the text, like the Parakeet option. `SFSpeechRecognizer` needs the Speech Recognition
permission even on-device. The newer `SpeechAnalyzer` (macOS 26) docs say that permission
flow applies to `SFSpeechRecognizer` only, which suggests no extra prompt, but that wasn't
tested: running it might have shown a permission prompt, which this research was told not to
do. The English models are already installed on this Mac. `research/wake-word/apple/apple-wake.swift`
runs it over the same clips for Savi (hand test 3). Voice Control can also map a phrase to
⌥Space without any work in Morse, set up by the user in System Settings → Accessibility →
Voice Control → Commands.

## How it was measured

- **Test set** (`make_testset.py`): "Hey Morse" and "Morse" spoken by macOS `say`, 28 English
  voices (US, UK, Australian, Irish, Indian, South African), at 150, 185 and 230 words per
  minute, in four conditions: clean, pink noise at 20 dB and 5 dB signal-to-noise, and babble
  (four other voices talking at once) at 10 dB. The voices are split: 13 make every clip that
  gets scored (156 "Hey Morse", 156 "Morse"); the other 15 are only used to train the one
  detector that needed training. Nothing is scored on a voice it was trained on.
- **Near-misses**: 20 phrases ("Morse code", "more", "horse", "hey Mars", "of course", "hey
  Morris", "remorse", "hey nurse", "Norse", …), each in the 13 test voices, clean and in babble:
  520 clips. A near-miss counts as accepted if the detector fires anywhere in it.
- **False accepts per hour**: LibriSpeech test-clean (CC BY 4.0), 5.4 hours of people reading
  books aloud, run as 87 continuous streams. "Morse" never occurs in it; "more" 120 times,
  "of course" 12, "horse" 6. Any hit is false; hits under 2 s apart count once. Read speech is
  easier than conversation, TV or podcasts, so these are floors.
- **Latency**: the first hit minus the end of the phrase. Parakeet's figure includes its
  transcription time (it only knows once that's done); the small models take a few
  milliseconds per 80–100 ms step (3–9% of a core), so theirs is left as the audio delay. A few are slightly negative: the detector
  fired on the end of "Morse" a little before the trimmed end of the clip's speech.
- **Control rows**: openWakeWord and LiveKit both ship a fully trained stock wake model for
  the same phrase, made with each project's own recipe. The same 13 voices and four conditions
  saying that phrase (156 clips) show what a properly trained model of each family does on this test.
- **CPU, energy, wakeups** (`bench.py live`, `wake-parakeet live`): audio handed over in
  80–256 ms chunks at real-time speed, as a microphone delivers it, for 5 minutes of a quiet
  room and 5 minutes of continuous speech. CPU time and energy are the kernel's own counts
  for the process (`proc_pid_rusage`, `ri_energy_nj`). The measuring script alone (waking every
  100 ms, no detector) measured 0.04% CPU. **Not counted**: the microphone itself (audio
  capture runs in macOS's `coreaudiod`), and Parakeet's work on the Neural Engine and GPU,
  which the per-process CPU energy counter doesn't include.
- **Memory**: model size on disk, and how much the process grew over the measuring script alone.
  The Python processes carry an interpreter, NumPy and 10 minutes of audio (128 MB with no
  detector); a Swift build would be smaller.

### Tuning done

- **sherpa-onnx**: tried with the project's example settings (threshold 0.25, boost 1.0), and
  with a lower threshold (0.1), more boost (2.0) and three extra spellings of "Morse" the model
  tends to hear ("mors", "moors", "mores"). The tuned one (`heyv`) is in the main table.
- **openWakeWord**: the official recipe is written for Linux and its negative data is
  non-commercial, so `train_oww.py` trains a small head (two layers) on openWakeWord's
  front end from 15 `say` voices (180 clips per phrase) and LibriSpeech **dev**-clean as
  negatives. Six minutes on the CPU. It's the cheapest possible version, not the official one.
- **Parakeet**: Silero VAD (FluidAudio) checks each 256 ms; every 0.5 s, if the last 2 s held
  speech, Parakeet transcribes them and the text is searched for "hey morse". Run plain, and
  with Morse's word checker given "Morse" and "hey Morse", the way the app handles any
  unusual word.
- **Two stages**: the small detector fires first, then Parakeet transcribes the 2 s before
  the hit and keeps it only if the text says "hey Morse". A cheap first stage and a stricter second
  one is a common way to cut false wakes.

## Results

### "Hey Morse"

156 clips of "Hey Morse" (13 voices × 3 speeds × 4 conditions), 520 near-miss clips, 5.4 h of
LibriSpeech. "Near-misses accepted" is the average over the 20 near-miss phrases (the two
that contain "Morse" itself, "Morse code" and "I learned Morse code as a kid", are left out)
plus "Morse" said alone.

| Detector | Training | Missed | Missed: clean / pink 20 dB / pink 5 dB / babble 10 dB | Near-misses accepted | False wakes per hour | Phrase end → detection, p50 / p90 |
|---|---|---|---|---|---|---|
| openWakeWord, small model we trained (threshold 0.5) | 6 min, 15 `say` voices | **10.9%** | 15% / 0% / 0% / 28% | 7.8% | 2.0 | about 0 / 65 ms |
| same, threshold 0.97 | | 15.4% | 23% / 0% / 0% / 38% | 5.5% | 0.7 | about 0 / 94 ms |
| same, then Parakeet + word list checks | | 34.0% | 21% / 15% / 38% / 62% | 3.2% | **0** | about 0 / 191 ms |
| same, then plain Parakeet checks | | 72.4% | 56% / 59% / 80% / 95% | 0% | 0 | about 0 / 199 ms |
| sherpa-onnx, tuned | none | 39.1% | 31% / 21% / 49% / 56% | 7.9% | 0 | 480 / 580 ms |
| sherpa-onnx, project's example settings | none | 56.4% | 54% / 36% / 62% / 74% | 0.8% | 0 | 400 / 550 ms |
| sherpa-onnx tuned, then Parakeet + word list checks | none | 59.6% | 56% / 36% / 62% / 85% | 4.3% | 0 | 526 / 624 ms |
| Parakeet listening (VAD + 2 s windows) | none | 69.9% | 49% / 69% / 77% / 85% | 0% | 0 | 316 / 941 ms |
| Parakeet + "Morse" on the word list | none | 26.3% | 5% / 21% / 36% / 44% | 30.7% | 3.7 | 319 / 895 ms |
| Porcupine | in Picovoice Console | not run | | | | |
| Apple SpeechAnalyzer | none | not run (hand test 3) | | | | |
| LiveKit WakeWord | via LiveKit Cloud | not trained yet (`research/wake-word/livekit/train.sh`, Savi's account) | | | | |

"About 0": the small model fires as "Morse" ends, sometimes a few tens of milliseconds before
the trimmed end of the clip (the p50 is −55 ms). Parakeet's numbers include its transcription
time; when it's the second check, that check adds about 130 ms at p90.

Which near-misses fired most: the trained model on "hey Maurice" and "hey horse" (23%),
"hey Morris" and "hey nurse" (19%), "remorse" (15%), "Morse" alone (5%); sherpa on "hey
Morris" (50%), "hey Maurice" (46%), "hey Mars" (23%); Parakeet with the word list on "hey
Morris" and "hey Maurice" (81%), "hey Moe's" (73%), "hey moss" (69%), "hey Mars" (65%).

### Controls: properly trained models on the same test

Both projects ship a stock wake model for the same phrase, made with their own full recipe.
Same 13 voices, speeds and noise, saying that phrase (156 clips). Their near-miss column is the Morse near-misses, i.e. unrelated speech:

| Model | Missed | Missed: clean / pink 20 dB / pink 5 dB / babble 10 dB | Near-misses accepted | False wakes per hour | Phrase end → detection, p50 / p90 |
|---|---|---|---|---|---|
| openWakeWord's stock model (CC BY-NC-SA) | 9.0% | 0% / 0% / 21% / 15% | 0% | 0 | 45 / 185 ms |
| LiveKit's stock model (Apache-2.0) | 33.3% | 62% / 28% / 23% / 21% | 0.2% | 0 | 110 / 370 ms |

LiveKit missing more with *no* noise than in babble is odd. Adding a −60 dBFS noise floor to
the clean clips didn't change it (15 of 39 caught either way). A guess, not checked: its
training speech comes from cloud TTS voices that sound unlike macOS `say`, and noise hides
the difference. LiveKit's own benchmark, on its own voices and 24 h of TV, music and podcasts,
puts it well ahead of openWakeWord. These `say` clips are one data point, and both models
need a real-voice test before anyone trusts either ranking.

### Training "hey Morse" properly

| | What it takes | Data leaves the Mac? | Result license |
|---|---|---|---|
| openWakeWord, official recipe | Linux or Colab with a GPU; ~100k Piper TTS clips; 17 GB of negative features; ~1.5 h | Only if run in Colab | Training negatives are CC BY-NC-SA; the shared front end is a re-implementation of Google's Apache-2.0 speech embedding, but the README puts "all included pre-trained models" under CC BY-NC-SA. Unclear for an MIT app **(unverified)** |
| openWakeWord style, our own data (what we did, scaled up) | This Mac; more voices (Piper's are MIT/various, `say` voices are Apple's), LibriSpeech (CC BY) and other open negatives, near-misses like "hey Morris" as hard negatives | No | Ours, if the front end's license is settled |
| LiveKit WakeWord | `livekit-wakeword setup` + `train` on this Mac (~1 h); ~2,800 clips through LiveKit Inference TTS; ~4 GB of noise and speech downloads | The phrase text goes to LiveKit Cloud to be spoken; a LiveKit Cloud account is required | Apache-2.0 (the NOTICE covers weights) |
| Porcupine | Picovoice Console, in the browser | Yes, and at every run | Proprietary; users need keys |

### "Morse" alone

| Detector | Missed | Near-misses accepted | Fired on "Morse code" | Fired on "more" / "remorse" / "Norse" | False wakes per hour |
|---|---|---|---|---|---|
| openWakeWord, small model trained on "Morse" | 9.6% | 18.4% | 69% | 38% / 27% / 27% | 2.2 |
| sherpa-onnx, tuned | 35.3% | 7.3% | 50% | 0% / 54% / 15% | 1.7 |
| Parakeet listening | 71.8% | 0% | 46% | 0% / 0% / 0% | 0 |
| Parakeet + word list | 14.7% | 62.0% | 85% | 65% / 88% / 62% | 54.8 |
| For comparison, the same small model on "Hey Morse" | 10.9% | 7.8% | 4% | 4% / 15% / 0% | 2.0 |

## What it costs to leave it listening

Real-time runs, 5 minutes of a quiet room then 5 minutes of continuous speech each, with the
Mac otherwise idle. Energy is the kernel's estimate of the CPU energy each process used.

| Detector | Quiet room: CPU / energy | Someone talking: CPU / energy | Wakeups a second | Memory added | Model on disk |
|---|---|---|---|---|---|
| LiveKit WakeWord (its stock model) | 3.9% / 8 mW | 3.8% / 8 mW | 13 | +54 MB | 7.4 MB |
| sherpa-onnx, tuned | 3.3% / 15 mW | 3.2% / 14 mW | 10 | +45 MB | 5 MB |
| openWakeWord (its stock model) | 8.0% / 34 mW | 8.6% / 34 mW | 13 | +185 MB | 2.4 MB + 1 MB |
| Parakeet listening (Silero VAD, then Parakeet on speech) | 0.7% / 0.7 mW | 12.4% / 57 mW, **plus Neural Engine and GPU, not counted** | 4 / 12 | 457 MB peak (Swift; Parakeet loaded) | 1 MB VAD; Parakeet already there |
| Measuring script alone, no detector | 0.04% / 0.1 mW | 0.04% / 0.1 mW | 10 | 128 MB (Python, NumPy, audio) | — |
| Morse today, idle (scoreboard, 0.3.5) | 0.21% / 0.1 mW | — | 0 | 55 MB | — |

- **Percent of a core** is per process: 4% means about 1/25 of one CPU core, continuously.
- **The numbers move with where macOS runs the work.** An earlier run of the same three
  small detectors, while other heavy jobs were running, read 1.1–2.9% of a core but 41–141 mW:
  less CPU time on the fast cores, more energy per second. Take them as "a few percent of a
  core, tens of milliwatts", not as exact figures.
- **Parakeet** transcribed 585 two-second windows in 5 minutes of talk (about two a second).
  In a quiet room its voice detector never let anything through. So its cost depends on how
  much talking happens near the Mac: little in a quiet office, a lot on calls or with a TV
  on. Its Neural Engine and GPU energy isn't in the per-process counter, so 57 mW is a floor.
- **Not measured**: the microphone itself. Keeping audio capture running all day is done by
  macOS's `coreaudiod` and the audio hardware, and is likely the same for every option. Hand
  test 4 covers it.
- **Battery, as arithmetic, not a measurement** (this Mac is a Mac mini): 8–34 mW for 8 hours
  is 0.06–0.27 Wh, about 0.1–0.5% of a 53.8 Wh MacBook Air battery per working day, plus the
  microphone. Parakeet listening near steady talk would be at least 0.46 Wh a day on CPU alone.
- **Memory**: Morse idles at 55 MB today. A small detector adds tens of MB; Parakeet listening
  means keeping the 0.6B model active all day, peaking at 457 MB in this test.

### The orange dot stays on

Whenever any app has the microphone open, macOS shows an orange dot in the menu bar, and
Control Center names the app ([Apple, macOS 26 guide](https://support.apple.com/guide/mac-help/mchl50f94f8f/mac)).
A wake word needs the microphone open all the time it's on, so the dot is on all the time.
There is no public API to hide it, and Apple's docs don't describe one; the only ways around
it found were third-party system hacks. This is unavoidable, and arguably right: it's the
system telling the user Morse is listening. Two consequences: someone glancing at the menu
bar can no longer tell "Morse is listening for the wake word" from "Morse is taking
dictation" by the dot (Morse's own mark has to say which), and on a MacBook the hardware
cuts the mic when the lid closes, so listening stops then ([Apple platform security](https://support.apple.com/guide/security/secbbd20b00b/web)).

## How dictation should end

With the key, letting go (or a second tap) ends dictation. With a wake word there's no key.
Three ways:

**A pause.** Dictation ends after N seconds of silence (a voice detector; FluidAudio's
Silero VAD is already a dependency, and its Parakeet end-of-utterance model is another
option). How often would a pause cut someone off mid-thought? From `pauses.py` on
LibriSpeech test-clean (2,620 sentences, 7.4 s on average; Silero VAD in 30 ms frames):

| Ends after a pause of | Sentences with a longer pause inside (cut short) |
|---|---|
| 0.5 s | 27.5% |
| 0.75 s | 8.5% |
| 1.0 s | 2.6% |
| 1.5 s | 0.2% (4) |
| 2.0 s | 0.04% (1) |

That's fluent read speech. People dictating stop to think, so real numbers will be worse;
1.5–2 s is the least it should be, and every second of it is added to release → paste.
Today release → paste is 220 ms (median, 0.3.5, `docs/quality/scoreboard.md`), so a 2 s
pause makes hands-free text land about ten times later than letting go of the key.

**A spoken word.** "Done", "stop", "over". In the same 5.4 hours of ordinary speech,
"done" came up 4.4 times an hour, "over" 10.9, "stop" 1.5, "end" 3.3. Honoured anywhere,
"done" would end someone's dictation about every 14 minutes of talking. Honoured only as the
last word before a pause, it's rarer: 2 of 2,620 sentences end in "done". It also has to be
transcribed while the user talks (so Morse knows it was said) and cut from the text.

**Both**, plus the key: the pause ends it, "done" followed by a short pause ends it sooner,
and ⌥Space still ends it at once.

## "Morse" alone, or "Hey Morse"?

"Hey Morse" (see the last table in Results). The case against "Morse" alone:

- **It's a real word people say.** "Morse code" fired every detector that can hear "Morse"
  at all, 46–85% of the time. That isn't a detector failing; the word was said. A developer
  talking about Morse (the app) on a call would wake it too.
- **It's short, and it rhymes.** One syllable gives a detector little to go on. The same
  small model, trained the same way, accepted 18% of near-misses on "Morse" against 8% on
  "Hey Morse": "more" 38%, "Norse" and "remorse" 27%.
- **What it costs**: one more syllable, about 0.2 s of speech ("Hey Morse" took 0.69 s at the
  median in these clips). Detection after the phrase ends was about the same for both.

"Morse" alone would be viable only with a second check strict enough to ignore "Morse code",
which in these tests also threw away most real wakes.

## Privacy

While waiting for the wake word, audio would live only in a few seconds of memory (the
detector's window, ~1–2 s; 2 s for the Parakeet check) and be overwritten as new audio
arrives. Nothing would be written to disk, logged or sent before the wake word, and the
detectors here make no network calls (Porcupine's key check was the one exception, and it's
out). After the wake word, dictation is handled as today: the cleanup call only if the user
turned it on, history as ADR 0013 says.

What changes: today the rule is "the mic is used only while the user has asked: holding the
key, or tapped on until tapped off". A wake word means the mic is open whenever the setting
is on, and the user's "asking" becomes the setting plus the phrase. That's a change to a
privacy rule, which is why it needs Savi's decision and an ADR, and why it should be visible
(the orange dot plus Morse's own mark) and easy to turn off.

Things that would leak if built carelessly, for the eventual spec: no logging of what the
detector heard (even "near-miss: hey Morris" is what the user said), no saving of audio
around false wakes for "improving the model", and a false wake should paste nothing if
nothing follows it.

## The stage in the app

Built after ADR 0018 was accepted: `MorseWake` (ADR 0020), measured with
`research/wake-word/stage` on prerecorded audio only, with LiveKit's stock wake model standing in
until "hey Morse" is trained.

**Words said straight after the phrase.** `say` spoke "<the stock phrase>, <sentence>" in the 13 test
voices, 10 sentences, with no gap and with a 300 ms gap (260 clips; the detector woke on 122
of them, in line with the 33–47% it misses on `say` voices). The detector fired 0.16 s after
the phrase ended at p50, 0.49 s at p90, counting the 100 ms the mic hands audio over in. The
clip then starts some time before the wake, and goes through Parakeet and `SpokenEdges`:

| Clip starts before the wake | First word of the sentence kept | Phrase left in the text | Word errors against the sentence |
|---|---|---|---|
| 0 s | 67.2% | 0% | 13.5% |
| 0.2 s | 95.1% | 0% | 6.7% |
| 0.5 s | 91.8% | 0% | 7.4% |
| 1.0 s | 93.4% | 0% | 6.5% |
| **1.5 s (built)** | **96.7%** | **0%** | **6.0%** |
| 2.0 s | 96.7% | 0% | 5.8% |
| *The sentence said alone, same voices* | | | *6.6%* |

Starting at the wake loses the first word a third of the time. A short reach back keeps it
but leaves a piece of the phrase that Parakeet writes as a stray word ("this", "harvest");
reaching back far enough for the whole phrase lets Parakeet write the whole phrase and the stage
cut it. The four first-word misses at 1.5 s were Parakeet mishearing the sentence ("Admiral
conducted the list"), not lost audio.

**What listening costs.** `wake-stage live 300`: `WakeListener` with a recording played as
its mic in real time (the real mic never opened), 5 minutes of a quiet room, then 5 of
LibriSpeech speech. This process only; `coreaudiod`'s share of real capture isn't in it.

| | CPU | Energy | Wakeups/s | Memory footprint | False wakes |
|---|---|---|---|---|---|
| Quiet room | 1.96% | 19.8 mW | 11.9 | 131 MB | 0 |
| Speech | 1.42% | 26.7 mW | 11.9 | 144 MB | 0 |
| *LiveKit in Python, same audio (above)* | *3.85% / 3.77%* | *8.1 / 8.1 mW* | *12.5* | | |

ONNX Runtime's defaults first gave 35% CPU and about 520 mW: its thread pool spins waiting
for work between the 80 ms steps. One thread with spinning off (`ORTRuntime.sessionOptions`)
brought it to the row above. The energy is still above Python's; where the rest goes is
open. The app grows from 32 MB to 70 MB (Release, arm64): about 30 MB of ONNX Runtime,
linked in, and the 7.4 MB model.

## Hand tests for Savi

These need a real voice and the real microphone, which this research didn't use.

1. **Your voice, your room.** With whichever detector is picked, built behind a debug flag:
   say "hey Morse" 30 times at normal volume from your chair, 10 from across the room, 10
   with music or a video playing. Count misses. Then leave it on through a normal workday
   (meetings, video, music) and count false wakes. Target to beat: fewer than one false wake
   a day, and fewer than 1 in 10 missed.
2. **The dot.** With listening on, check the orange dot is there and Control Center names
   Morse, and that it goes away when the wake word is turned off.
3. **Apple's recognizer.** In Terminal, from the repo:
   `swiftc -O -parse-as-library research/wake-word/apple/apple-wake.swift -o /tmp/apple-wake && /tmp/apple-wake research/wake-word/.data/testset`
   (after `research/wake-word/get-data.sh` and `make_testset.py`). It reads files only; if it
   asks Terminal for Speech Recognition, either answer is fine and worth noting. Send the
   last lines it prints.
4. **Battery** (on a MacBook): Activity Monitor → Energy, Morse's "Energy Impact" with the
   wake word off for an hour, then on for an hour, same work. Also the "Avg Energy Impact"
   column for `coreaudiod`, which does the mic capture and isn't in our numbers.
5. **Ending.** Dictate three long messages hands-free with a 1.5 s and a 2 s pause rule and
   note how often it cut you off and how slow the paste felt.

## Sources

- openWakeWord: https://github.com/dscripka/openWakeWord (README: licenses, training,
  targets); training features https://huggingface.co/datasets/davidscripka/openwakeword_features
- LiveKit WakeWord: https://github.com/livekit/livekit-wakeword (README, NOTICE in the
  v2.1.4 release, `client/python/TRAINING.md`, `client/swift/README.md`)
- sherpa-onnx keyword spotting: https://k2-fsa.github.io/sherpa/onnx/kws/index.html, model
  https://github.com/k2-fsa/sherpa-onnx/releases/tag/kws-models, GigaSpeech terms
  https://huggingface.co/datasets/speechcolab/gigaspeech
- Picovoice: https://picovoice.ai/docs/faq/general/, https://picovoice.ai/docs/porcupine/,
  https://github.com/Picovoice/porcupine/blob/master/Package.swift,
  https://github.com/Picovoice/wake-word-benchmark
- Apple: https://developer.apple.com/documentation/speech/asking-permission-to-use-speech-recognition,
  https://developer.apple.com/documentation/speech/speechanalyzer,
  https://developer.apple.com/documentation/speech/assetinventory,
  https://support.apple.com/guide/mac-help/mchl50f94f8f/mac
- FluidAudio: https://github.com/FluidInference/FluidAudio (VAD, Parakeet EOU, custom vocabulary docs)
- LibriSpeech: https://www.openslr.org/12/ (CC BY 4.0)
