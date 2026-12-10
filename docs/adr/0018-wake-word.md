---
status: accepted
date: 2026-12-08
note: "Savi, 2026-12-08: decisions 1-3 as recommended (off by default, \"Hey Morse\", ends on a 2 s pause, \"done\" or the key). Decision 4: a model trained on \"hey Morse\"; LiveKit WakeWord (clean license; Savi opens the LiveKit Cloud account for training). Building waits for his account and his voice recordings. The body's \"Status: proposed. Nothing is built\" is from when it was written; the wake word is built since ADR 0020, on LiveKit's stock \"hey Jarvis\" model, and since ADR 0037 it only asks the assistant."
deciders: [Savi]
area: [privacy, speech, permissions, performance]
related: [0003, 0012, 0013, 0014]
code: [research/wake-word/]
---

# 18. A wake word can start dictation, chosen by Savi from four open decisions

Status: **proposed**. Nothing is built. Evidence and method:
[`docs/research/wake-word.md`](../research/wake-word.md); scripts to rerun it:
`research/wake-word/`.

**Context.** Today dictation starts when the user holds or taps ⌥Space. Savi wants to be
able to say "hey Morse" instead. That needs the microphone open whenever the feature is on,
which changes the privacy rule "the mic is used only while the user has asked: holding the
key, or tapped on until tapped off". It may also add a dependency (a detector and its
model), and it changes how dictation ends, since there's no key to let go of.

Six detector families were compared. All measurements are on this Mac with prerecorded
audio only: `say` voices (13 scored, 15 others used only for training), four noise
conditions, 20 near-miss phrases, and 5.4 hours of LibriSpeech read speech for false
accepts. Real voices in real rooms will do worse for every option.

| Detector ("Hey Morse", 156 clips) | Needs training | Missed | Near-misses accepted | False wakes / hour | Detection after phrase (p90) | CPU, someone talking | License |
|---|---|---|---|---|---|---|---|
| openWakeWord front end + small model we trained in 6 min | yes | 10.9% | 7.8% | 2.0 | 65 ms | 8.6% / 34 mW | Apache-2.0 code; front end's model license unclear |
| same, stricter threshold | yes | 15.4% | 5.5% | 0.7 | 94 ms | same | same |
| same, then Parakeet + word list checks | yes | 34.0% | 3.2% | 0 | 191 ms | + a transcription per wake | same |
| sherpa-onnx keyword spotter, tuned | no | 39.1% | 7.9% | 0 | 580 ms | 3.2% / 14 mW | Apache-2.0 code; model license not stated |
| Parakeet listening (VAD + 2 s windows) | no | 69.9% | 0% | 0 | 941 ms | 12.4% / 57 mW + Neural Engine | already in Morse |
| Parakeet + "Morse" on the word list | no | 26.3% | 30.7% | 3.7 | 895 ms | more than the line above | already in Morse |
| *Control: openWakeWord's own "hey Jarvis"* | *full recipe* | *9.0%* | *0%* | *0* | *185 ms* | *8.6% / 34 mW* | *CC BY-NC-SA* |
| *Control: LiveKit's own "hey Jarvis"* | *full recipe* | *33.3%* | *0.2%* | *0* | *370 ms* | *3.8% / 8 mW* | *Apache-2.0* |

Not measured: Porcupine (needs a Picovoice account and an online-checked key; no plan
exists for personal or non-commercial use, so it can't ship in an MIT app whose users
would each need one), Apple's SpeechAnalyzer (running it might have shown a permission
prompt; a script is ready for Savi), LiveKit WakeWord on "hey Morse" (its trainer makes
speech through LiveKit Cloud, which needs an account), the microphone's own energy, and any
real voice.

Facts that hold whichever detector is picked:

- **The orange mic dot is on the whole time** the wake word is on. macOS shows it whenever
  an app has the mic open and offers no way to hide it. On a MacBook the mic is cut when the
  lid is closed, so listening stops then.
- **Energy.** The small detectors used 3–9% of one core and 8–34 mW of CPU energy
  on an idle Mac (Morse idles at 0.2% and 0.1 mW today), and wake the CPU 10–13 times a
  second. Parakeet listening costs 0.7% in a quiet room but 12% and 57 mW while people talk
  nearby, plus Neural Engine work the counter doesn't see. The microphone's own cost
  (`coreaudiod`) wasn't measured. As arithmetic, 8–34 mW for a working day is 0.1–0.5% of a
  MacBook Air battery, plus the microphone.
- **Ending.** In 5.4 h of read speech, a 1.5 s pause rule would have cut 0.2% of sentences
  short and a 1.0 s rule 2.6%; real dictation has more thinking pauses. Whatever the pause,
  it's added to release → paste (220 ms today). "Done" occurs 4.4 times an hour in ordinary
  speech, but ends only 2 of 2,620 sentences.
- **Privacy before the wake word**: audio held only in a rolling buffer of about 2 s in
  memory, overwritten continuously; nothing saved, logged or sent. None of the candidates
  besides Porcupine makes a network call while listening.

**Decision (proposed): four calls for Savi.** Each lists the options and the research's
recommendation with its reason. Savi's answer goes in the PR, then this ADR is marked
accepted (or rejected) with the choices filled in.

1. **On or off by default.**
   - Off; turned on in Settings, with a line saying the orange dot will stay on. *(recommended)*
   - On for everyone.

   Recommendation: **off**. It keeps the mic open all day, which is the one thing Morse's
   privacy promise is built around not doing, and it costs energy on a laptop. People who
   want it will look for it.

2. **The phrase.**
   - "Hey Morse". *(recommended)*
   - "Morse" alone.
   - Something the user types in (only the no-training detectors can do this).

   Recommendation: **"Hey Morse"**. "Morse" alone is a word people say: every detector that
   could hear it fired on "Morse code" 46–85% of the time, and the same small model trained on
   "Morse" accepted 18% of near-misses ("more" 38%, "remorse" and "Norse" 27%) against 8% for
   "Hey Morse". The extra syllable costs about 0.2 s of speech.

3. **How dictation ends.**
   - A pause only (1.5–2 s of silence).
   - A spoken word only ("done").
   - A pause, or "done" followed by a short pause, whichever comes first; ⌥Space also ends
     it at once. *(recommended)*

   Recommendation: **both, plus the key**, starting with a 2 s pause. The pause is the only
   one that works with no words to remember; "done" lets people who know it skip the wait;
   "done" counts only as the last word before a pause because it's an ordinary word
   (4.4 times an hour in speech). The 2 s is a starting point for hand test 5, not a
   measured answer.

4. **The detector.**
   - **LiveKit WakeWord, trained for "hey Morse"**. Apache-2.0 for code and weights, a
     maintained Swift package for macOS 14+, the lowest CPU energy measured (8 mW). Costs: a
     LiveKit Cloud account to train it (the phrase text goes to LiveKit's TTS, once, at
     development time; users' Macs never contact LiveKit), ONNX Runtime as a new dependency,
     and a 7.4 MB model. Its "hey Jarvis" control missed 33% here, worse than openWakeWord's
     9%, while LiveKit's own benchmark says the opposite. *(recommended)*
   - **Our own model on openWakeWord's front end**, trained on this Mac from open data (the
     prototype above, scaled up with more voices and "hey Morris"-style hard negatives). No
     account, nothing leaves the Mac. Costs: settling the front end's license (a
     re-implementation of Google's Apache-2.0 speech embedding, shipped under the repo's
     CC BY-NC-SA model license), ONNX Runtime, 8.6% of a core, and owning a training
     pipeline.
   - **Parakeet listening**, no new dependency: as measured it misses 70% of wakes, or wakes
     on "hey Morris" 81% of the time with the word list. Not usable without a better way to
     hear "Morse".
   - **sherpa-onnx**, no training and any phrase the user types: misses 39%, and its model
     has no stated license.
   - **Apple SpeechAnalyzer**: not measured (hand test 3). Probably shares the no-training
     problem with "Morse".
   - **Porcupine**: ruled out. Every developer needs a Picovoice business account, the key is
     checked online, and there's no plan for open-source users.

   Recommendation: **a dedicated model trained on "hey Morse"**, the only family that came
   close. Start with **LiveKit WakeWord**, because its license is clean for an MIT app and
   it's the cheapest to leave running. The `say`-voice result against it is the open risk, so
   train both LiveKit and the openWakeWord-style prototype and let hand test 1 (Savi's voice,
   his room, a workday) pick. Training LiveKit's means Savi opening a LiveKit Cloud account
   (its free allowance and pricing weren't checked); if he'd rather not, the
   openWakeWord-style model goes ahead alone. Ship neither unless it misses fewer than 1 in 10 and wakes
   falsely less than once a day. Parakeet as a second check is a dial for later: it took
   false wakes to zero here but tripled misses.

**Consequences.**

- If accepted, the privacy rule in `AGENTS.md`, `README.md` and ADR 0013 ("the mic is used
  only while the user has asked") gets a second case: "or the wake word is turned on, and
  then audio stays in a rolling memory buffer until the phrase is heard". The mark and the
  pill need a "listening for the wake word" state distinct from "taking dictation"
  (ADR 0011, via `concept-loop`).
- A new model download follows ADR 0014 (pinned commit, hashes in the app). A new
  dependency (ONNX Runtime) would need its own line in the spec.
- Building it starts with `grill-me` → `to-spec`, and hand test 1 in the research doc before
  anything ships to testers.
- Revisit if: hand test 1 misses more than 1 in 10 or wakes falsely more than once a day;
  LiveKit or openWakeWord change licenses; Apple ships a keyword-spotting API; or Picovoice
  offers a plan open-source users can use.
