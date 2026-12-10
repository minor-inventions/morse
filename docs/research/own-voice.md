# Morse hearing itself on speakers

Behind ADR 0044 (accepted 2026-12-09), which extends ADR 0040. Bench: `research/own-voice/`
(recorded and rendered clips only; no microphone was opened).

## 1. The problem

Talking over Morse (ADR 0040, PR #127) dips Morse's voice when the mic hears speech while it
talks, and stops it when the words are for Morse. On speakers this runs on Apple's
voice-processing canceller. On Savi's Mac (a 4-channel USB mic at 48 kHz, a monitor's
speakers over the display connection at 44.1 kHz, two clocks) the canceller leaves a lot of
Morse in the mic: 0.05–0.09 RMS while Morse talks, against 0.11–0.16 for his voice, about
−5 dB. One 13 s answer dipped three times: one real interruption, two echoes. The gate
starts above the echo it hears in the answer's first second, but echo peaks still cross it.

Goal: Morse never takes its own voice for the user, on any speakers, and still stops within
0.3–0.6 s for a real interruption.

## 2. How others avoid hearing themselves

- **Smart speakers and phones** (Echo, HomePod, phones on speaker) own the speaker and the
  mic on one clock, a fixed distance apart, so a linear canceller converges and stays
  converged; then a residual suppressor. Morse has neither: any mic, any speakers, often on
  two clocks.
- **Personal voice activity detection** (Google's Personal VAD, 2020; VoiceFilter-Lite) asks
  "is this the enrolled user?" frame by frame, from a voiceprint. Google uses it for Voice
  Match, not mainly for echo.
- **Voice agents** (ChatGPT voice, Gemini Live, LiveKit Agents) lean on the platform's
  canceller, recommend headphones, and resume after a "false interruption" with no words.
  LiveKit adds Krisp's background-voice cancellation (proprietary, cloud-licensed).
- **Neural echo cancellation** (the AEC Challenge's models: DTLN-aec, and newer joint
  cancel-and-denoise models) takes the mic and what was played and learns to remove echo the
  linear filter misses: distortion, drift, a speaker it has never seen.

## 3. What was measured

`research/own-voice/bench.py` builds the scene Savi's Mac has, on files:

- **Morse's real voices**: Kokoro (`af_heart`) and Phonon, rendered on this Mac from the
  models Morse already downloaded, plus Apple's Flo and Reed; 12 answers each, 7.6 minutes of
  Morse talking. Fish Audio isn't in: there are no saved clips and the bench never reads
  the keychain.
- **Users**: 6 `say` voices cutting in ("Wait, go back to the first part", "Stop", …) and
  40 real people reading (LibriSpeech test-clean, the first seconds of an utterance). 288
  interruptions per row, at 25–70% of the answer.
- **Echo path**: monitor speakers (no deep bass, a little distortion), on their own clock
  (20–60 ppm faster, 20–60 ms late), through **real rooms** (24 bedroom, kitchen, living-room
  and office impulse responses from the MIT survey), plus room noise.
- **Apple's canceller can't run on files.** A linear canceller with residual suppression
  stands in. It has already heard an earlier answer (Apple's runs all conversation), and the
  echo is scaled so it leaves **−10, −5 (Savi's) or −1 dB** against the user's voice.
  It's gentler than Savi's real echo: today's gate dips falsely 1.5 times a minute on it,
  where his log shows more. Read the numbers as a comparison between methods.
- **Detectors**: today's `BargeIn` rules, ported (50 ms slices, the echo floor from the
  first second, dip after 300 ms, judge at 600 ms, resume after 1.5 s), then the text check
  on Parakeet's transcript. Speaker checks run every 300 ms on the last 0.5 or 1.0 s that
  were mostly above the gate. Neural cancellers run on the stand-in's output ("after Apple")
  or on the raw mic with Morse's playback as the reference ("instead of Apple").

A false dip is any dip while only Morse talks. An interruption is caught when a dip (or an
accepted speaker check) starts during it. Latency is from the user's first sound. "Words
heard" is the share of the user's words in Parakeet's transcript of the whole interruption
(98% with no echo).

## 4. Results

At Savi's level (−5 dB echo after the canceller), 7.6 min of Morse talking, 288
interruptions. CPU is one core's share while Morse is talking, on this Mac (M-series).
Every row also keeps today's text check, so a false *stop* needs a false dip first.

| Method | False dips / min of Morse talking | Interruptions caught | Latency (median) | User's words heard | CPU | Download | Licence | Privacy |
|---|---|---|---|---|---|---|---|---|
| Today: Apple + echo-floor gate | 1.5 (0.9 false stops) | 90/288 | 550 ms | 41% | none | none | — | nothing kept |
| Gate without the echo floor | 6.4 | 64/288 | 320 ms | 41% | none | none | — | nothing kept |
| Speaker check, enrolled user (CAM++), after Apple | 0 | 55/288 | 1.7 s | 41% | 2% | 29 MB | card says "other" | voiceprint |
| … WeSpeaker ResNet34 | 0 | 107/288 | 1.5 s | 41% | 3% | 27 MB | Apache-2.0 | voiceprint |
| … TitaNet-small | 0 | 152/288 | 1.2 s | 41% | 1% | 40 MB | CC-BY-4.0 | voiceprint |
| Not Morse's voice (CAM++, no enrollment), after Apple | 0 | 8/288 | 1.7 s | 41% | 2% | 29 MB | "other" | nothing kept |
| User minus Morse (CAM++), after Apple | 0 | 171/288 | 1.1 s | 41% | 2% | 29 MB | "other" | voiceprint |
| Apple + LocalVQE v1.3 | 0 | 158/288 | 960 ms | 24% | 8% | 20 MB | Apache-2.0 | nothing kept |
| Apple + LocalVQE v1.2 | 0 | 201/288 | 770 ms | 39% | 5% | 5 MB | Apache-2.0 | nothing kept |
| Apple + DTLN-aec 512 | 0.5 (0 false stops) | 122/144 | 340 ms | 59% | 5% | 41 MB | MIT | nothing kept |
| **LocalVQE v1.2 instead of Apple** | **0** | **275/288** | **380 ms** | **69%** | **5%** | **5 MB** | **Apache-2.0** | **nothing kept** |
| LocalVQE v1.3 instead of Apple | 0 | 272/288 | 530 ms | 66% | 8% | 20 MB | Apache-2.0 | nothing kept |
| DTLN-aec 512 instead of Apple | 0.3 (0 false stops) | 127/144 | 330 ms | 72% | 5% | 41 MB | MIT | nothing kept |

Notes on the table:

- Speaker checks: thresholds set to the lowest that gives no false accept on Morse-only
  clips. Allowing 0.5 a minute lifts "user minus Morse" to 179–201/288 at about 1 s. The
  latency is long because a 0.5 s window of mixed voice rarely clears the bar on the first
  try; it clears it a few checks later.
- The neural rows use the room's rule alone after the canceller (`Audio.quiet`, or 0.004 for
  the LocalVQE rows, twice the room): with the echo gone there's nothing to set a floor
  above. With today's 0.01: v1.2 instead of Apple 261/288 at 430 ms; v1.3 257/288 at 600 ms.
- DTLN rows: 144 interruptions (the `say` users only; DTLN runs in a Python loop here).
- At −1 dB (louder echo), LocalVQE v1.2 instead of Apple: 0 false dips, 265/288, 525 ms.
  At −10 dB, v1.3 instead of Apple: 0, 278/288, 375 ms.

### 4.1 Speaker verification

A speaker model can tell Savi from Kokoro on clean audio easily. What it gets here is half a
second of the user's voice mixed with Morse's echo, or Morse's echo distorted by speakers,
a room and the canceller. All three models struggle with that:

- **Rejecting Morse's own voice, with no enrollment**, barely works: 0–56 of 288 at no false
  accepts. The leftover echo doesn't sound like the clean Kokoro the print came from, and a
  print learned live from the answer's own first second ("live" in the JSON) does little
  better (24–98).
- **Accepting only the enrolled user** works better, and **user minus Morse** best, but tops
  out around 60% caught at no false dips, and needs about a second.
- It costs little (1–3% of a core, 3–9 ms per check) but needs a voiceprint: personal data,
  an enrollment, and a delete button.

### 4.2 Neural echo cancellation

[LocalVQE](https://github.com/LocalAI-io/LocalVQE) (Apache-2.0) cancels echo, noise and
reverb in one small model, 16 ms at a time, from the mic and what was played. FluidAudio,
which Morse already ships, has it in Core ML (`LocalVqeManager`, `FluidInference/localvqe-coreml`,
v1.2: 1.3M weights, 5.3 MB; v1.3: 4.8M, 20 MB). No new dependency.

- **Fed the raw mic, it leaves Morse's echo 50–55 dB under the user's voice**, where the
  stand-in left it 5 dB under. Nothing was left to dip on in any row: 0 false dips across 7.6 minutes at every
  level, every voice, every room.
- **It really cancels.** With a wrong reference or a silent one it removes nothing (−0.5 dB),
  so it isn't muting the mic while Morse talks.
- **Separate clocks and late display audio don't break it**: from 50 to 600 ms late and
  40 or 200 ppm apart, still 0 false dips and 18–23 of 24 caught (`results/robust-*.json`).
- **After Apple's canceller it does worse** than instead of it: the stand-in's suppression
  has already bent the user's voice, and LocalVQE then takes more of it away (24–39% of words
  heard). Apple's real canceller may differ; the bench can't tell.
- **It lowers the user's voice while Morse talks** (double talk): about 0.13 RMS in, 0.04–0.08
  out. The gate after it has to use the room's rule on its own output, not the user's level
  from before it.
- The small **v1.2 beat v1.3 here**: more caught (275 vs 272), sooner (380 vs 530 ms), more
  words heard (69 vs 66%), at 60% of the CPU and a quarter of the size.
- **DTLN-aec** (MIT) is quicker to let the user through (330 ms) and keeps the most words
  (72%), but still dips falsely 0.3–0.5 times a minute, is 41 MB, and ships as TFLite, which
  Morse doesn't carry (it would need a Core ML or ONNX conversion).

### 4.3 macOS Voice Isolation

Voice Isolation is a mic mode the user picks in Control Center while an app that uses voice
processing has the mic. It isolates the voice from other sounds. It can't run on files, so
it isn't in the table. What's known:

- It applies only inside Apple's voice processing, so it touches Morse's mic only while the
  canceller (`Duplex`) runs. If Morse stops using Apple's voice processing in conversations
  (below), Voice Isolation no longer applies to Morse at all.
- Morse can read it (`AVCaptureDevice.activeMicrophoneMode`) and open the picker
  (`AVCaptureDevice.showSystemUserInterface(.microphoneModes)`); it can't set it.
- It's built for noise and other voices, not for echo of the app's own speech, which is
  speech. Whether it helps or hurts with Morse's echo is a hand test (below). Suggesting it
  in the UI would be a new prompt for a fix that isn't measured; not recommended.

## 5. Recommendation

Savi took it as written (2026-12-09). What was built differs in three details, all in ADR
0044: headphones keep Apple's canceller as before; the gate's floor behind the model is
0.004, not 0.01, and the user's usual level isn't used; and the stage is `CancelledMic`
(MorseAudio) with the model behind a protocol, `LocalVqeCanceller` in MorseSpeech.

**Morse cancels its own echo on speakers with LocalVQE v1.2, on the plain mic, instead of
Apple's voice processing, during conversations only.** Keep today's dip-first rules on its
output, with the room's rule as the gate. No voiceprint.

- **A new stage, `EchoCanceller`** (MorseAudio): the mic and what Morse played in, the mic
  without Morse out, 16 ms at a time, through FluidAudio's `LocalVqeStream`. Pinned download
  like Kokoro (5.3 MB, once, checked against Morse's hashes). On from a conversation's first
  question to its end, only when the output isn't headphones (headphones need nothing).
- **The reference is what actually played**: a tap on Morse's own output mixer, so a dip to
  a third is in it, at the mic's rate, with host times. LocalVQE tolerated 600 ms of
  misalignment, so no delay estimation is needed to start.
- **The wake word and barge-in hear its output** while it runs, as they hear `Duplex` today.
  The 0.8 wake threshold during answers stays until a hand test says it can go.
- **`BargeIn` on its output**: gate = the room's rule (`Audio.quiet`, or twice the room); the
  echo floor goes (there's nothing left to measure), and the user's level is learned on the
  same stream. Dip after 300 ms, judge at 600 ms, resume after 1.5 s: as today.
- **Keep the text check** ("mostly Morse's own sentences" → echo; "mm-hmm" → go on). It's
  free, and it's the backstop if a speaker setup beats the canceller.
- **Keep Apple's voice processing as the fallback** when the model isn't downloaded or
  fails, and behind a hidden switch.
- **Counts only in the log**: per conversation, dips, stops, resumes, echoes; once a
  second while it runs, the echo removed in dB and the CPU share. Never audio or words.

What's lost: Apple's voice processing also lowered other apps' audio while Morse talked
(ADR 0027) and offered the Voice Isolation mic mode. macOS has no other public way for an
app to lower other apps, so on speakers that ducking goes (Call 3).

Speaker verification isn't worth a voiceprint today: after LocalVQE there's no echo left
for it to reject, and on Apple's leftover echo it catches at most 60% of interruptions at
about a second. It would earn its place for a different job, ignoring the TV or another
person in the room, which this research didn't measure. That's a separate ADR if Savi wants
it.

## 6. Calls for Savi

1. **The canceller in conversations on speakers**: **LocalVQE v1.2 instead of Apple's
   (recommended)** · LocalVQE after Apple's (keeps Apple's ducking and Voice Isolation; fewer
   caught, fewer of your words, in the bench) · keep Apple's only and tune the gate.
2. **Voiceprint**: **none (recommended)** · opt-in enrollment (5 sentences, stored only on
   this Mac in the app's support folder, never synced or logged, a delete button) used as a
   second check on speakers.
3. **Other apps' audio while Morse talks on speakers**: **no longer lowered (recommended;
   music in the room is noise LocalVQE removes, not echo)** · keep it by choosing "after
   Apple's" in Call 1.
4. **Voice Isolation**: **say nothing in the UI (recommended)** · show the mic-mode picker once
   when Morse detects heavy echo.

## 7. Hand tests (Savi)

1. **Monitor speakers + USB mic**: 5 answers of 10 s or more at normal volume, saying nothing.
   Expect no dips (log: `barge-in: … 0 dips`). Then talk over 5 answers: each stops within
   about half a second. Then say "mm-hmm" over 2: Morse dips and comes back.
2. **Loud**: the same at the volume you'd use across the room.
3. **AirPods**: talk over 3 answers (headphones path: no canceller; same as today), and check
   the mic switch to AirPods mid-conversation doesn't leave the canceller on.
4. **MacBook speakers and mic** (one clock): 3 answers silent, 3 interrupted.
5. **Voice Isolation** (today's build, Apple's canceller): turn it on in Control Center during
   a conversation, and note whether dips while you're silent go up or down.
6. Parakeet and Smart Turn through LocalVQE: ask 5 follow-ups after answers; transcripts as
   good as without it.

## 8. Not measured

Apple's real canceller and Voice Isolation (they don't run on files), Savi's own room,
speakers and voice, Fish Audio's voice, music or a video playing at the same time (other
audio isn't in the reference, so LocalVQE treats it as noise or speech), and long
conversations (the bench's answers are 4–12 s).
