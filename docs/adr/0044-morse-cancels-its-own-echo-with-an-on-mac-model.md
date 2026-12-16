---
status: accepted
date: 2026-12-09
deciders: [Savi]
area: [speech, privacy, performance, dependencies, pipeline]
supersedes: []
extends: [0040]
related: [0014, 0020, 0027, 0035]
code: [Packages/MorseKit/Sources/MorseAudio/CancelledMic.swift, Packages/MorseKit/Sources/MorseAudio/PlayedReference.swift, Packages/MorseKit/Sources/MorseAudio/VoiceOut.swift, Packages/MorseKit/Sources/MorseAudio/ConversationAudio.swift, Packages/MorseKit/Sources/MorseSpeech/LocalVqeCanceller.swift, Packages/MorseKit/Sources/MorseAudio/Duplex.swift, Packages/MorseKit/Sources/MorseWake/BargeIn.swift, Packages/MorseKit/Sources/MorseWake/BargeIn+Speakers.swift, App/AppModel/AppModel+BargeIn.swift, research/own-voice/]
---

# 44. Morse cancels its own echo with an on-Mac model in conversations on speakers

Date: 2026-12-09. Status: accepted. Savi took every recommended call below ("go with the
picks", 2026-12-09): LocalVQE instead of Apple's canceller on speakers, no voiceprint, other
apps no longer lowered on speakers, nothing for Voice Isolation in the UI. Research:
[`docs/research/own-voice.md`](https://github.com/minor-inventions/morse/blob/e83d904/docs/research/own-voice.md); bench: `research/own-voice/`
(recorded and rendered clips only, no microphone).

**Context.** ADR 0040 lets the user talk over Morse on speakers: speech above the echo
Apple's canceller leaves dips Morse, and words for Morse stop it. On Savi's Mac (USB mic at
48 kHz, a monitor's speakers at 44.1 kHz on their own clock) Apple's canceller leaves echo
about 5 dB under his voice, and Morse dipped at its own voice twice in one 13 s answer.

The bench rebuilt that on files: Morse's real voices (Kokoro, Phonon, Apple's Flo and Reed),
monitor speakers on a drifting clock, 24 real rooms, 6 synthetic and 40 real human voices
cutting in (288 interruptions per condition), and a stand-in for Apple's canceller (which
can't run on files) tuned to leave Savi's −5 dB. At that level:

| | False dips / min | Caught | Latency | User's words heard | CPU | Size |
|---|---|---|---|---|---|---|
| Today (Apple + echo-floor gate + text check) | 1.5 | 90/288 | 550 ms | 41% | — | — |
| Best speaker check (enrolled user minus Morse's voice, CAM++) | 0 | 171/288 | 1.1 s | 41% | 2% | 29 MB |
| Rejecting Morse's voice, no enrollment | 0 | 8–56/288 | 1.4–1.7 s | 41% | 1–3% | 27–40 MB |
| Apple + LocalVQE v1.2 | 0 | 201/288 | 770 ms | 39% | 5% | 5 MB |
| **LocalVQE v1.2 instead of Apple** | **0** | **275/288** | **380 ms** | **69%** | **5%** | **5 MB** |

LocalVQE (Apache-2.0; in Core ML in FluidAudio, which Morse already ships) leaves Morse's
echo 50–55 dB under the user's voice, removes nothing when given the wrong reference (so it
cancels, it doesn't mute), and held with display audio 50–600 ms late and clocks 40–200 ppm
apart. Speaker verification needs a voiceprint and still misses 40% of interruptions on
Apple's leftover echo; after LocalVQE there's nothing left for it to reject. macOS Voice
Isolation can't run on files; it only applies inside Apple's voice processing, and Morse
can't turn it on.

**Decision** (Savi's calls, below, all as recommended).

1. **An echo-cancelling stage in MorseAudio** (`CancelledMic`): any mic in, each chunk
   converted to 16 kHz and paired with what Morse played at the same moments, the mic
   without Morse out, with the host times of the mic audio it came from. The model sits
   behind a protocol (`EchoCancelling`, in MorseCore): FluidAudio's LocalVQE v1.2
   (`localvqe-v1.2-1.3M-16ms`, 5.3 MB, `LocalVqeCanceller` in MorseSpeech), in 16 ms hops.
   Downloaded once from a pinned Hugging Face commit (`4205430781c2`) and checked against
   Morse's hashes (ADR 0014), as Kokoro is. Tested on recorded clips
   (`EchoCancellerTests`; `research/own-voice/fixture.py` writes the clips on the Mac, since
   audio never goes in the repo).
2. **On speakers, during a conversation, it replaces Apple's voice processing**: from a
   conversation's first question to its end, the wake listener's mic is the plain mic
   through the model (`ModelCancelledAudio`); never for the all-day listener. With
   headphones, conversations keep Apple's voice processing as before (the mic doesn't hear
   Morse there). Apple's (`Duplex`) is also the fallback: until the model is on the Mac
   (its download starts at the first conversation on speakers, for the next one), if it
   fails to load, and for the rest of the run if it fails mid-conversation (back to the
   usual mic for that one). Hidden switch: `defaults write fyi.savi.morse
   assistantEchoModel -bool NO` uses Apple's on speakers too. Both kinds share one
   protocol, `ConversationAudio`, so the app picks one per conversation and the rest
   doesn't change.
3. **The reference is what actually played**: Morse's voice goes out through an engine of
   its own (`VoiceOut`, output only, so no second mic), and a tap on its mixer (so a dip to
   a third is in it) writes what went out, at 16 kHz, into `PlayedReference`, placed by the
   host time it was rendered. Each mic chunk takes the reference for the same host times.
   The speakers and the mic keep their own devices and clocks: a few samples of jitter are
   ignored, drift re-places the next chunk by its host time, and the reference leads the
   echo by the output's latency plus the room, which the model absorbs (it held at 50 to
   600 ms in the bench).
4. **Barge-in reads its output**: the gate is the room's rule on that stream, from the
   first slice (`BargeIn.afterModel`): 0.004 or twice the room. The echo floor measured in
   each answer's first second isn't used behind the model, and nor is the user's usual
   level: the model lowers the user's voice while Morse talks, so it would set the bar too
   high. The floor is 0.004, not `Audio.quiet` (0.01): the model's output is near silent
   between words, and at 0.01 a short gap between them restarted the 300 ms run (bench:
   275 of 288 caught in 380 ms at 0.004, 261 in 430 ms at 0.01, no false dips at either).
   Dip after 300 ms, judge at 600 ms, resume after 1.5 s, the text check (backchannels,
   Morse's own sentences heard back), the 0.8 wake threshold while Morse plays and the
   self-wake guard all stay. Behind Apple's canceller, barge-in is as ADR 0040 has it.
5. **No voiceprint** (Call 2). If Savi wants one later, for ignoring other people or a TV,
   it gets its own ADR: opt-in, a five-sentence enrollment, stored only on this Mac in the
   app's support folder, never synced, logged or sent, and deletable in Settings.
6. **Logs**: counts and levels only. Per conversation: which canceller and why, and dips,
   stops, resumes, echoes (as today). Once a second while it runs: dB removed while Morse
   played and the model's share of a core. A failure logs an error's kind. Never audio,
   words or a voiceprint.

**Network.** One new pinned model download (5.3 MB) from Hugging Face, the first time a
conversation runs on speakers, the same way Kokoro and Parakeet download. No audio or text
leaves the Mac.

**Calls for Savi** (decided 2026-12-09, all as recommended).

1. The canceller in conversations on speakers: **LocalVQE v1.2 instead of Apple's
   (recommended)** · LocalVQE after Apple's (keeps Apple's ducking and Voice Isolation;
   201/288 caught, 39% of words in the bench) · Apple's only, gate tuned.
2. Voiceprint: **none (recommended)** · opt-in enrollment used as a second check on speakers.
3. Other apps' audio while Morse talks on speakers: **no longer lowered (recommended)** ·
   lowered, which means "after Apple's" in Call 1 (macOS has no other public way).
4. Voice Isolation: **nothing in the UI (recommended)** · show the mic-mode picker once when
   Morse detects heavy echo.

**Consequences.** On speakers, Morse should stop dipping at itself on any speakers and mic,
and stop for the user sooner (380 ms median in the bench, against 550 ms) with more of their
words heard. It costs about 5% of one core while a conversation is open on speakers, and a
5.3 MB download. Other apps are no longer lowered while Morse talks on speakers, and Voice
Isolation no longer applies to Morse in conversations. The bench used a stand-in for Apple's
canceller and real rooms' impulse responses, not real speakers; revisit if Savi's hand
tests on his monitor speakers still show dips with nobody talking, if Parakeet or Smart Turn
get worse through LocalVQE, or if music playing in the room makes Morse dip (other audio
isn't in the reference).
