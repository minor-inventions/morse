# Multi-turn conversations with the assistant

Savi, 2026-12-09: "when the assistant is on, it's pretty much single turn right now where I
say something and I get a response and that's the end of the conversation. But… it should be
multi turns… I may ask something, then get an answer. I could interject or ask something
again and expect an answer. There needs to be a better system and architecture for the LLM to
understand that okay, the human has now stopped talking and to stop responding until I say
hey Jarvis or the wake word again."

This is the research behind ADR 0040 (proposed). Nothing is built. The one measurement is
`research/multi-turn/bargein.py`: prerecorded audio only, no microphone, nothing sent.

## 1. Today

A turn is: wake word → listen → Smart Turn or the 2 s rule ends it (ADR 0035) → Parakeet →
`Route` → the brain (`Assistant`, one user message, no history) → `Sentences` → the voice →
marks, board or canvas (`AssistantTurn`) → idle. What that means in use:

- **No memory.** "What about Postgres?" after an answer about SQLite reaches the brain alone.
  Local history (ADR 0013, 0026) keeps each question and answer on disk, but nothing reads it
  back into the next question.
- **Every follow-up needs the wake word or the key**, ADR 0027's call 4 ("not in v1").
- **Interrupting only stops.** The key, Esc or the wake word stop the answer (ADR 0027), and
  the pill goes idle. To ask the next thing you say the wake word again: two wakes for one
  correction.
- **Pictures leave after each answer.** The board leaves 3 s after the voice (ADR 0036, call
  3), so "now add Oracle" has nothing to add to.

## 2. How others do it

| Product | Follow-up without the wake word | Interrupting | Ends when | Sources |
|---|---|---|---|---|
| Alexa Follow-Up Mode | 5 s window (2018), light stays on; Alexa+ reportedly about 8 s. Opt-in. Not while music or a call plays | Wake word | Window ends; "thank you", "stop" | [MacRumors](https://www.macrumors.com/2018/03/09/amazon-alexa-follow-up-mode/), [TechCrunch](https://techcrunch.com/2018/03/10/now-you-can-have-a-conversation-with-alexa-without-screaming-hey-alexa-for-every-request/), [SmartScope](https://smartscope.blog/en/blog/alexa-keeps-listening-blue-light-stays-turn-off-2026/) (secondary) |
| Google Assistant, Continued Conversation | About 8 s on speakers and displays, about 10 s on phones. Opt-in | Wake word | Window ends; "stop", "thank you" | [Google Nest Help](https://support.google.com/googlenest/answer/7685981?hl=en), [Google blog](https://blog.google/products/assistant/chatting-your-google-assistant-just-got-easier/) |
| Gemini Live | A session; Google's help says it listens up to 15 s for follow-ups | Talk over it | You end it, or silence | A Google help page, seen in search results only |
| ChatGPT Advanced Voice | A session until you end it. Turns end on the server (`semantic_vad`, with an eagerness setting) | Talk over it; the cut answer is truncated to what was heard (`conversation.item.truncate` with `audio_end_ms`) | You end it | [OpenAI Realtime VAD](https://developers.openai.com/api/docs/guides/realtime-vad), [client events](https://developers.openai.com/api/reference/resources/realtime/client-events) |
| Siri | Not checked against current Apple docs. Apple has published research on device-directed speech detection (telling speech meant for Siri from the rest) | — | — | — |
| LiveKit Agents | A session | VAD barge-in with `min_duration` / `min_words`; **false interruptions**: if no words follow within `false_interruption_timeout`, the agent resumes where it stopped (`resume_false_interruption`). **Adaptive** mode: a model tells a real interruption from a backchannel ("mm-hmm"). The history is truncated to what the user heard | `user_away_timeout` (15 s default) | [Turns overview](https://docs.livekit.io/agents/logic/turns/) |
| Pipecat | A session | Interruption strategies (a minimum word count before the bot stops), and a filter that mutes speech-to-text while the bot talks. Turn ends from Smart Turn, the model Morse already uses (ADR 0035) | — | Pipecat docs (from memory, not rechecked this session) |

What carries over:

- **The window is short and visible**: 5–15 s, with a light or an on-screen state, and
  opt-in on the speakers (Alexa, Google). Sessions that never time out (ChatGPT, Gemini Live)
  live in an app the user opened for that purpose; Morse lives in the background, like the
  speakers.
- **Closing words are universal**: "thank you", "stop", "that's all".
- **The cut answer goes into the history as heard**, not as written (OpenAI, LiveKit), so the
  model doesn't think it said things the user never heard.
- **A false interruption shouldn't cost the answer** (LiveKit): pause, wait for words, resume
  if none come.
- **Echo is the hard part of talking over the assistant.** ADR 0027 already noted users
  reporting ChatGPT's Mac voice mode cutting itself off on speakers.

## 3. Barge-in, measured on recorded clips

`research/multi-turn/bargein.py`. Twelve answers in two `say` voices the users don't have
(Flo, Reed), 24 clips, about 4 minutes of Morse talking. Each is played through a simulated
echo path: a small laptop speaker (250 Hz–7 kHz, distorting about 2 dB at its peaks), 1.5 ms of
air plus 10 ms of device latency, a room with RT60 0.35–0.5 s, and the wake word test set's
real room hum. The user's voice is mixed in at a fixed level. Echo levels are given as Morse's
echo at the mic against the user's own voice there: −6 dB (quiet speakers), 0 dB, +6 dB (loud,
or a MacBook at high volume), and headphones (−40 dB leakage, no room).

Echo cancellers:

- **raw**: none.
- **aec**: a linear frequency-domain NLMS canceller, 512 ms filter, that pauses learning when
  the user talks over it. About 10 dB of echo reduction here.
- **aec+res**: the same with residual-echo suppression, the way WebRTC's AEC3 and Apple's voice
  processing work. About 20 dB here.

Apple's voice processing (`AVAudioInputNode.setVoiceProcessingEnabled`) can't run on files, so
it isn't measured. It's tuned by Apple for exactly this and will likely do better than this
canceller; how much better is hand test 3.

Detectors, each firing at most once every 2 s:

- **loud**: Morse's own "someone is talking" rule (`DictationEnd.speaking`: louder than
  `Audio.quiet` or twice the room), held 300 or 500 ms.
- **gated**: the same, but only where the cleaned mic is at least half as loud as the
  canceller's own prediction of the echo there (an echo-aware VAD).
- **wake**: the bundled wake word detector, "hey Jarvis" at 0.5, as it runs today.

Interruptions: six phrases ("Hey Jarvis, stop.", "Stop.", "Never mind.", "Wait, go back to the
first part.", …) in six user voices, started a third of the way into each answer, 144 trials
per row; "caught" means the detector fired between the first word and 0.5 s after the last.
Backchannels: "mm-hmm", "okay", "right", "yeah", 48 trials, which a good detector would let
pass.

| Echo | Canceller | Loud 300 ms: false stops a minute | caught | Gated 300 ms: false a minute | caught | Wake word: false a minute | "Hey Jarvis, …" caught | "Mm-hmm" stops (loud 300 / gated) |
|---|---|---|---|---|---|---|---|---|
| speakers -6 dB | raw | 27.81 | 123/144 (836 ms) | — | — | 0.0 | 36/48 (925 ms) | 28/48 / — |
| speakers -6 dB | aec | 18.12 | 122/144 (331 ms) | 17.1 | 121/144 (329 ms) | 0.0 | 37/48 (879 ms) | 36/48 / 40/48 |
| speakers -6 dB | aec+res | 6.89 | 143/144 (260 ms) | 6.12 | 143/144 (267 ms) | 0.0 | 48/48 (876 ms) | 48/48 / 48/48 |
| speakers 0 dB | raw | 28.58 | 124/144 (932 ms) | — | — | 0.0 | 13/48 (966 ms) | 30/48 / — |
| speakers 0 dB | aec | 27.3 | 124/144 (947 ms) | 19.9 | 118/144 (948 ms) | 0.0 | 33/48 (909 ms) | 29/48 / 37/48 |
| speakers 0 dB | aec+res | 10.97 | 133/144 (295 ms) | 8.42 | 131/144 (276 ms) | 0.0 | 47/48 (872 ms) | 44/48 / 43/48 |
| speakers +6 dB | raw | 29.09 | 124/144 (941 ms) | — | — | 0.0 | 2/48 (1002 ms) | 25/48 / — |
| speakers +6 dB | aec | 29.6 | 122/144 (948 ms) | 22.45 | 113/144 (950 ms) | 0.0 | 12/48 (1010 ms) | 30/48 / 26/48 |
| speakers +6 dB | aec+res | 17.35 | 113/144 (922 ms) | 8.93 | 113/144 (433 ms) | 0.0 | 42/48 (872 ms) | 38/48 / 29/48 |
| headphones | raw | 0.0 | 142/144 (268 ms) | — | — | 0.0 | 47/48 (830 ms) | 48/48 / — |

24 answers, 3.92 minutes of Morse talking. A detector fires at most once every 2 s, so about 29 false stops a minute is the ceiling: every 2 s. Latency in brackets is the median from the first word of the interruption. With no canceller the loudness rule fires on Morse's echo every 2 s, so its "caught" there means nothing.

What it says:

- **Morse's voice never woke the wake word**, in any condition, raw or cleaned. Today's
  wake-word stop (ADR 0027) has no false-stop problem in this bench.
- **But the wake word goes deaf over Morse's voice on speakers without a canceller**: raw, it
  caught 36 of 48 "Hey Jarvis, …" interruptions with quiet speakers, 13 at 0 dB and 2 at
  +6 dB. With cancellation and suppression it caught 48, 47 and 42. So today's "say the wake word to stop" mostly
  works only with quiet speakers or headphones.
- **Loudness-based barge-in ("just talk") isn't usable on speakers with this canceller**: even
  with suppression and the echo gate, Morse would cut itself off 6–9 times a minute. On
  headphones it's clean: no false stops, 142 of 144 interruptions caught, about 270 ms after
  the first word.
- **It can't tell a backchannel from an interruption**: "mm-hmm" stopped Morse in 25–48 of 48
  tries in every row, and 48 of 48 on headphones. That's what LiveKit's adaptive model is for; Morse would need a short
  transcript check (one or two words, in a list) before stopping for good, with LiveKit's
  pause-and-resume so a false stop doesn't lose the answer.

### 3.1 Morse waking itself

saviii/morse#122 (ADR 0037) makes the wake word during an answer stop it and start a new
question. So if Morse's own voice sets off the wake word, it cuts its own answer off and
listens. `bargein.py selfwake` and `thresholds.py` measure that: ten answers in which Morse
says the phrase ("Say hey Jarvis, then your question"), the name alone ("Jarvis is the
assistant in the Iron Man films") or something near it ("Hey Travis, the meeting moved",
"Hey, Jarvis Street is two blocks north"), each in both Morse voices, through the same echo
paths.

| | Clean (straight in) | Speakers, raw | Speakers, aec | Speakers, aec+res | Headphones |
|---|---|---|---|---|---|
| Says "hey Jarvis" (8) | 6 | 3 | 0–1 | 2 | 0 |
| Says "Jarvis" alone (6) | 0 | 0 | 0 | 0 | 0 |
| Near misses (6) | 0 | 2–3 | 1 | 2 | 0 |

(Ranges are across the three speaker levels.) The ordinary answers in §3 never woke it; these
do. The near misses never fire on clean audio but do through a room: the echo's reverb smears
"Hey Travis" towards "hey Jarvis".

Two guards tried:

- **Only when someone else is loud enough** (the `gated` rule for 300 ms in the 1.5 s before
  the wake): no help. Morse's leftover echo passes it as easily as a person does.
- **A higher wake threshold while Morse plays.** Peak scores, all 20 self-wake clips against
  48 "Hey Jarvis, …" interruptions:

  | Threshold while Morse talks | −6 dB, aec+res | 0 dB, aec+res | +6 dB, aec+res | 0 dB, raw |
  |---|---|---|---|---|
  | 0.5 (today) | self 4/20, user 48/48 | self 4/20, user 47/48 | self 4/20, user 42/48 | self 5/20, user 13/48 |
  | 0.7 | self 0/20, user 43/48 | self 1/20, user 40/48 | self 1/20, user 36/48 | self 1/20, user 2/48 |
  | **0.8** | **self 0/20, user 39/48** | **self 0/20, user 40/48** | **self 0/20, user 28/48** | self 0/20, user 1/48 |
  | 0.9 | self 0/20, user 32/48 | self 0/20, user 24/48 | self 0/20, user 9/48 | self 0/20, user 0/48 |

  With a canceller, 0.8 removes every self-wake here and keeps 83% of real interruptions at
  normal volume (58% at loud). Without one, any threshold that stops self-wakes also stops
  the user. So on speakers the wake-word stop needs the canceller either way.

Cheaper guards that need no audio at all, since Morse knows what it's saying:

- The system prompt asks the brain not to say the wake phrase (to say "the wake phrase").
- A wake heard while the sentence playing, or the one before it, contains the phrase's last
  word ("Jarvis", later "Morse") is ignored. The key and Esc still work.

When the phrase becomes "hey Morse" (ADR 0018), the second guard matters more: Morse will say
its own name. This bench can't measure that until the model exists; rerun it then.

## 4. A design

Four stages, each a small type in MorseKit with tests, plus the app glue.

### 4.1 `Conversation` (MorseAgent): what's remembered

An object that lives from the first wake (or key press) to the end, **in memory only**: never
written to disk, never logged (logs get counts and milliseconds, as today). Local history keeps
working as it does (each question and answer, ADR 0026's rules); the conversation is separate
and is dropped when it ends.

It holds the exchanges, each:

- the question as transcribed (after `SpokenEdges` and `Route`);
- the answer **as heard**: the sentences whose audio started, with the board's tags kept (so
  the brain knows what's on the board and its ids) and marks taken out (they pointed at a
  screen that's gone). A canvas page is kept as its tag and title only, not its HTML;
- whether it was cut off ("(interrupted)" appended, as OpenAI and LiveKit do).

**Trimming.** The newest exchanges up to a count and a size cap (Call 4), dropped oldest first,
whole exchanges at a time so the prefix stays stable for caching. A dropped exchange is gone
for good: no summarizing (that would be another brain call and another thing to send).

**The screen.** Read each turn, as today, and sent **only with the newest question**; earlier
screens are never resent. If the window's text is the same as last turn's, the screen is
replaced by a one-line "(the screen hasn't changed)" so a picture isn't uploaded twice.
Reasons: what the user asks about follows what's in front now; screens are the biggest part of
a request; old screens in the history would keep sending things the user may have closed; and
it keeps the cached prefix (system + earlier exchanges) identical from turn to turn.

**The brain gets history as messages.** `Question` gains `history: [Exchange]` (empty by
default, so nothing changes for one-shot callers). The Anthropic and OpenAI-compatible adapters
send it as alternating user and assistant messages, before the current one. The system prompt
gets two sentences: earlier turns are the same spoken conversation; and the "not for me" escape
(4.3).

### 4.2 Follow-ups without the wake word

When the last sentence has played, the conversation opens a **follow-up window** (Call 1). Its
rules are a pure type, `FollowUp` (MorseWake, beside `DictationEnd`):

- The user has to **start talking within the window**; once they have, the turn runs as a woken
  turn does today (Smart Turn and the 2 s rule end it, ADR 0035), however long it takes.
- The recording comes from the wake listener's hand-over (ADR 0020), reaching back 0.3 s so the
  first syllable isn't lost. With the wake word off, see Call 5.
- **Is it for Morse?** In order, cheapest first, all on the Mac:
  1. Loud enough and long enough to be speech (`DictationEnd.speaking`, 300 ms).
  2. Not much quieter than the user's own last turn (a person across the room or a TV is
     quieter at the mic than the user). The margin needs hand test 2; a starting point is
     12 dB.
  3. The transcript has words, and isn't only a backchannel ("mm-hmm", "okay").
  4. A closer ("thanks", "thank you", "that's all", "never mind", "stop", "goodbye", alone or
     ending the turn) ends the conversation instead (4.4).
  5. Then it goes to the brain as the next question. The brain may still answer with only
     `[[pass]]` when the words plainly aren't addressed to it (talking to someone else,
     reading aloud); Morse then says nothing and closes the conversation. Asking the brain
     doesn't send more than step 5 would anyway, and stops a reply to a TV.
- **What shows** (Call 3): the pill stays in its active shape after the answer and shows the
  voice bars dimmed while the window is open, then shrinks into the mark (ADR 0031's motion,
  ease-out, under 300 ms). The orange mic dot is already on when the wake word is on.

### 4.3 Barge-in

A pure type, `BargeIn` (MorseWake), fed slices of loudness, the canceller's echo estimate when
there is one, and wake-word hits, while Morse plays. It says `duck`, `stop`, `resume` or
nothing.

- **Always**: the key, Esc or the wake word. The key and the wake word **stop and listen**
  (#122 already does this for the wake word; here the new question joins the same
  conversation); Esc stops and **ends** the conversation.
- **Against self-wakes (§3.1)**: while Morse plays through speakers, the wake word needs 0.8
  instead of 0.5, and only with the canceller on (without it, speakers keep today's 0.5 and
  Morse may stop itself now and then); a wake during a sentence that says the phrase's last
  word is ignored; the prompt asks the brain not to say the phrase. Headphones need none of
  this.
- **With voice barge-in on** (Call 2): speech that passes `gated` for 300 ms **ducks** Morse to
  a third of its volume and transcribes; words that aren't a backchannel stop it and start the
  user's turn; "stop" or "never mind" stop it and open the follow-up window; nothing within
  1.5 s brings the volume back and the answer goes on (LiveKit's false interruption). The
  sentences that played go into the history.
- **The canceller**: Apple's voice processing, on an `AVAudioEngine` that plays Morse's voice
  and records the mic together (it cancels only what its own engine plays), switched on **for
  the length of a conversation only** (ADR 0027 already said "only for the length of an
  answer, never for the all-day wake listener"). Starting it at the wake gives it the seconds
  the user spends asking. It also ducks other apps' audio, which ADR 0027 call 3 asked for and
  couldn't build without it. It needs the mic permission the wake word already has; no new
  permission. Risks from ADR 0027 stand: it changes the input's gain and format (Parakeet and
  Smart Turn need hand tests through it), may take seconds to start, and misbehaves with
  separate mic and speakers (the Mac mini).
- **Headphones** (Bluetooth, USB headsets, the headphone jack's data source) are read from
  Core Audio's output device; no permission.

### 4.4 Ending

A conversation ends, and only the wake word or the key starts a new one, when:

- the follow-up window passes with no speech;
- the user says a closer (4.2), with no reply from Morse; the pill does the "done" beat
  (ADR 0031's pasted beat) and shrinks;
- the brain answers `[[pass]]`;
- **the front app changes** while the window is open (the user moved on);
- the user starts a dictation (⌥Space, or a woken turn routed to dictation);
- Esc;
- it's been idle for 5 minutes, or reached 20 exchanges (a cap on memory, not something the
  user should meet).

"Topic changes" aren't detected: telling one needs a model call, and a new topic in the same
conversation costs nothing but a few history tokens. The brain handles it.

### 4.5 Pictures across turns

Marks clear every turn: they point at a screen that may have changed. The board and the canvas
**stay up while the conversation is open** (Call 6), and leave when it ends:

- An answer with pieces but no `[[board …]]` adds to the board that's up, with the same ids
  ("now add Oracle" → `[[node o "Oracle"]] [[edge p o]]`), and its newest piece takes the ink.
  `BoardStage` already never moves drawn pieces and widens for new ones (ADR 0036).
- An answer with a new `[[board …]]` replaces it; an answer that points with marks fades it.
- The canvas: a follow-up's `[[step n]]` can light the page that's up; a new `[[canvas …]]`
  replaces it. How a follow-up edits a page is the canvas sessions' design.
- The history keeps each answer's board tags, so the brain knows the ids.

ADR 0036 call 3 ("leaves 3 s after the voice") becomes "3 s after the conversation ends".

### 4.6 Latency as history grows

What the brain reads per turn: the frozen system prompt (about 840 words, roughly 1,100
tokens; the canvas section adds about 220 words), then up to six exchanges (a few hundred
tokens each), then the current screen and question. The rule that keeps the first word fast:
**everything before the current turn is byte-identical to the previous request**, so caches
work.

- **Anthropic**: explicit `cache_control` breakpoints on the system prompt and on the last
  assistant message of the history. Claude Haiku 5.5's minimum cacheable prefix is 512
  tokens, so the system prompt alone qualifies; the default 5-minute lifetime outlasts any
  window, and each read renews it. Cache reads bill at a tenth or less of the input price.
  How much it saves of the first token isn't published for prefixes this small; measure with
  `turn-bench`-style timing on Savi's key (hand test 6).
- **OpenAI**: prefix caching is automatic from 1,024 tokens (from OpenAI's docs, not
  rechecked this session); the same layout gets it.
- **Local servers**: llama.cpp-based servers (LM Studio, Ollama) reuse the KV cache of an
  identical prefix by default; `mlx_vlm.server` wasn't checked. The picture goes in the
  current turn, after the text, so the history's prefix stays reusable.
- **Pre-warming** (a `max_tokens: 0` request with the system prompt at the wake, so the first
  question hits a warm cache) would send nothing of the user's, but it's a new kind of request
  to the provider: left out, and a later option.
- ADR 0035's early start, early screen read and speculative question all still apply to
  follow-up turns.

## 5. Calls for Savi

1. **The follow-up window.** Off (today) · 5 s · **8 s** · until a closer or 2 minutes of
   quiet. Recommended **8 s**: Google's length and Alexa+'s; long enough to read the answer
   and think. It restarts after each answer and never extends while Morse speaks.
2. **Talking over Morse.**
   - Key, Esc and the wake word only, now **stop and listen** instead of stopping. No
     canceller.
   - **The above, plus voice barge-in with headphones** (no false stops in the bench), and
     the wake word as the speaker's way in, with Apple's canceller on during a conversation
     so the wake word is heard over Morse. *(recommended)*
   - Voice barge-in on speakers too, after hand test 3 shows fewer than one false stop in
     ten answers.
3. **What shows while the mic is open.**
   - **The pill keeps its shape with the voice bars dimmed, no sound.** *(recommended:
     consistent with ADR 0035's "no new sound", and the dot is already on)*
   - The same, plus a soft tick when the window opens.
   - The same, plus a tick when it opens and another when it closes.
4. **History length.** 3 exchanges · **6 exchanges, at most about 3,000 tokens of history**
   · everything until the conversation ends (capped at 20). Recommended **6**: covers
   "what about…", "and the second one?", "go back to…"; more costs input on every turn.
5. **Follow-ups after the assistant key when the wake word is off.**
   - **No open mic; the conversation still holds for the window, and pressing the key again
     continues it.** *(recommended: the mic opens only when he presses)*
   - Yes, open the mic for the window after a key-asked answer.
6. **Pictures across turns.** **Stay up and extend while the conversation is open**
   *(recommended)* · clear every turn (today).
7. **Who decides speech in the window isn't for Morse.** On the Mac only (level, words,
   closers) · **those, then the brain may answer `[[pass]]`** *(recommended: it sends nothing
   step 5 wouldn't, and stops Morse answering the TV)*.

Keeping the mic open after an answer is a privacy-visible change; 1, 2, 3 and 5 are his.

## 6. Hand tests (Savi, his Mac, his voice)

1. Ask, then follow up within the window without the wake word ("what about Postgres?"); the
   answer uses the first one.
2. With a TV or a video playing across the room, and someone talking to him, let the window
   run out ten times: Morse answers none of it.
3. MacBook speakers at his usual volume, then high: twenty answers with Apple's canceller on,
   saying nothing. Count false stops. Then say "Hey Jarvis, stop" over ten answers. Then ask
   "what's the wake phrase?" and "who is Jarvis in Iron Man?" five times each: Morse must
   finish every answer.
4. Same on the Mac mini with its separate speakers and mic.
5. "Thanks" after an answer ends it; the next question needs the wake word.
6. A five-exchange conversation with the Anthropic brain: the log's first-token times for
   turns 2–5 against turn 1 (cache reads in the response's usage, counts only).
7. "Draw how a request reaches Postgres", then "now add a cache in front": the board grows.
8. Switch apps during the window: the pill shrinks, nothing is heard.

## 7. Build plan (phase 2, after Savi picks)

Stages, each with tests:

| Piece | Where | Tests |
|---|---|---|
| `Conversation`, `Exchange`, trimming | `MorseAgent/Conversation.swift` | trimming by count and size, whole exchanges, the screen only on the newest, interrupted answers kept as heard |
| `Question.history`; adapters send messages | `MorseModels` (Assistant.swift: one field; the two adapters' `body`) | request bodies with and without history; cache breakpoints placed; nothing else changes with an empty history |
| `FollowUp` window rules, closers, backchannels | `MorseWake/FollowUp.swift`, `MorseCore/Closers.swift` | starts in the window or not; level margin; closers end; backchannels don't start a turn |
| `BargeIn` rules | `MorseWake/BargeIn.swift` | duck, stop, resume on loudness series; wake hits at 0.8 while playing; wakes during a sentence with the phrase ignored; backchannel then resume |
| Answer as heard | `AssistantTurn` returns the sentences that started | stopped mid-answer keeps only what played |
| Duplex audio with voice processing | `MorseAudio/Duplex.swift`, `MorseVoice/Speaker.swift` | fakes only in CI; hand tests 3–4 for the real thing |
| Board continuity | `MorseOverlay/BoardStage`, `Visual.Builder` | pieces without a board tag add to the one up |
| Glue | `AppModel+Conversation.swift` (new); small hooks in `AppModel+Wake.swift` and `AppModel+Assistant.swift` | — |

Shared files and who owns them: `Route.swift` and the wake/key split (`morse-invocation`);
`AppModel+Wake.swift` (also `morse-invocation`: agree the hooks through the coordinator);
`Assistant.swift`'s prompt, `PageShell.swift` and `OverlayPage.swift` (the canvas sessions).
The build needs one field on `Question`, two sentences in the system prompt, and
`AssistantTurn` reporting what played.

`morse-invocation` (ADR 0037, saviii/morse#122) makes every woken turn a question and moves
`peek`/`isQuestion` out of `AppModel+Wake.swift`. That fits: a follow-up turn is always a
question too, so it skips `Route` and goes straight to the conversation. The conversation's
hooks into `AppModel+Wake.swift` (as #122 leaves it) are three: `heard()` during an answer
(#122 already stops and starts a new question; the new question joins the conversation, and
the 0.8 threshold and the text guard apply while Morse plays), the end of an answer (open the
window), and a turn that starts in the window (`watchEnding(background:)`, now internal, with
the window's start in place of the wake). Phase 2 builds on #122, not on today's main.

The voice barge-in and the canceller are the riskiest part and can ship after the rest:
history, the window, closers and "stop and listen" don't need them.
