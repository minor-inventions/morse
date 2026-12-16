---
status: accepted
date: 2026-12-09
deciders: [Savi]
area: [privacy, speech, pipeline, ui, performance, network]
supersedes: []
extends: [0023, 0026, 0027, 0035, 0036, 0037]
related: [0013, 0018, 0020, 0024, 0025, 0031]
code: [Packages/MorseKit/Sources/MorseAgent/Conversation.swift, Packages/MorseKit/Sources/MorseWake/FollowUp.swift, Packages/MorseKit/Sources/MorseWake/SelfWake.swift, Packages/MorseKit/Sources/MorseCore/Closers.swift, Packages/MorseKit/Sources/MorseModels/Exchange.swift, Packages/MorseKit/Sources/MorseAudio/Duplex.swift, Packages/MorseKit/Sources/MorseAudio/OutputDevice.swift, Packages/MorseKit/Sources/MorseWake/BargeIn.swift, Packages/MorseKit/Sources/MorseWake/BargeIn+Speakers.swift, App/AppModel/AppModel+Conversation.swift, App/AppModel/AppModel+BargeIn.swift]
---

# 40. A conversation keeps a few turns in memory, listens briefly after each answer, and ends on a closer, a timeout or a new app

Status: **accepted**. Savi, 2026-12-09: accepted all seven recommendations (the picks in
bold under "Calls for Savi"). Built in two PRs: the conversation, the window, closers,
stop-and-listen and the board carrying over first; Apple's canceller and voice barge-in
second (decisions 6's threshold and voice barge-in, and 7). The canceller starts at a
conversation's first question rather than at the wake, because the wake listener's mic can't
be swapped while the question records from it; it has a hidden off switch
(`assistantEchoCanceller`) in case hand test 4 shows it hurting Parakeet or Smart Turn. Savi chose dip-first barge-in on speakers on 2026-12-09, after the live test showed the
canceller running on his display speakers and USB mic: on speakers, only while the canceller
runs, speech above the echo it leaves (measured in each answer's first second) dips Morse to
a third; the transcript stops it only for words that aren't a backchannel, a closer or Morse's
own sentences heard back; "stop" and "never mind" stop it and open the window; 1.5 s with
nothing and it comes back up. Without the canceller, speakers stay on the wake word and the
key. The 0.8 wake threshold and the self-wake guard stay. Each conversation's end logs its
dips, stops, closers, resumes (false dips), backchannels and echoes; a hidden switch
(`assistantSpeakerBargeIn`) turns the speaker mode off. Research:
[`docs/research/multi-turn.md`](https://github.com/minor-inventions/morse/blob/e83d904/docs/research/multi-turn.md); the barge-in bench:
`research/multi-turn/bargein.py` (recorded clips only, no microphone).

**Context.** Every assistant answer is one turn: no memory of the last question, a follow-up
needs the wake word or the key again (ADR 0027 call 4), and the key or the wake word during
an answer only stops it. Savi wants back-and-forth: follow-ups, cutting in, and a clean end
after which only the wake word starts again.

Alexa and Google listen for 5–8 s after an answer, opt-in, with a light on, and end on "thank
you" or "stop". ChatGPT and Gemini Live hold a session in an app the user opened, and keep only
what was heard of an answer that was cut off; LiveKit Agents does the same, and resumes an
answer when an interruption turns out to have no words.

The bench played 24 of Morse's answers through a simulated laptop speaker, room and mic, with
and without an echo canceller, and mixed in 144 interruptions and 48 backchannels per
condition. Morse's own voice never set off the wake word. Without a canceller, the wake word
missed nearly every "Hey Jarvis, stop" said over Morse at 0 dB echo and louder; with one it
heard most. Loudness-based barge-in fired on Morse's own echo several times a minute on
speakers even with a canceller, never with headphones; and it stopped for "mm-hmm" most of the
time. Apple's voice processing can't be run on files, so its numbers wait for a hand test.

ADR 0037 (saviii/morse#122) makes the wake word during an answer stop it and start a new
question, so Morse saying the phrase can cut its own answer off. When it said "hey Jarvis",
it woke itself in 2–3 of 8 answers on speakers, with or without the canceller, and in 1–3 of
6 near misses ("Hey Travis"); never on headphones. With the canceller, a wake threshold of 0.8
while Morse plays stopped all 20 self-wakes and kept 39–40 of 48 real "Hey Jarvis"
interruptions at normal volume (28 when loud); without the canceller no threshold separates
them.

**Decision.**

1. **A `Conversation` in memory only** (MorseAgent), from the wake or the key to the end:
   each question, and each answer **as heard** (the sentences that started playing, board tags
   kept, marks dropped, "(interrupted)" when cut off). Never written to disk or logged; logs
   keep counts and milliseconds. Local history (ADR 0013, 0026) is unchanged.
2. **History to the brain** as user and assistant messages before the current question,
   trimmed oldest first by whole exchanges (Call 4). `Question` gains `history`, empty by
   default.
3. **The screen goes only with the newest question**, read each turn as today; earlier screens
   are never resent, and an unchanged screen is sent as one line instead.
4. **Cache-friendly order**: frozen system prompt, then the history, then the current screen
   and question. Anthropic gets explicit cache breakpoints after the system prompt and after
   the last history message; OpenAI and local servers reuse the identical prefix on their own.
5. **A follow-up window after each answer** (Call 1): speech that starts in it is a turn of the
   same conversation if it passes, on the Mac, a level check against the user's own last turn,
   has words, and isn't only a backchannel; the brain may still answer `[[pass]]` (Call 7).
6. **Interrupting**: the key and the wake word stop the answer **and listen** (into the same
   conversation); Esc stops and ends the conversation. Against self-wakes on speakers: the
   wake word needs 0.8 while Morse plays, with the canceller on; a wake during a sentence that
   says the phrase's last word is ignored; the prompt asks the brain not to say the phrase. Voice barge-in per Call 2: duck Morse, transcribe, stop on words that
   aren't a backchannel, resume after 1.5 s of none.
7. **An echo canceller during a conversation only**: Apple's voice processing on an engine
   that plays and records together, on from the wake until the conversation ends, never for the
   all-day wake listener. It also gives ADR 0027's ducking. No new permission.
8. **Ending**: the window passes; a closer ("thanks", "that's all", "never mind", "stop",
   "goodbye") with no reply; `[[pass]]`; the front app changes during the window; a dictation
   starts; Esc; 5 minutes idle or 20 exchanges. Then only the wake word or the key starts again,
   with no memory of the last conversation.
9. **Pictures** (Call 6): marks clear each turn; the board and canvas stay up while the
   conversation is open, and a follow-up's pieces without a new `[[board]]` add to the board
   that's up. ADR 0036's "leaves 3 s after the voice" becomes "3 s after the conversation
   ends".
10. **Stages, each with tests**: `Conversation`, `FollowUp`, `BargeIn`, `Closers`, a duplex
    audio engine, and `AssistantTurn` reporting what played.

**Network.** No new host or kind of call. Per question, the brain now also gets the earlier
questions and answers of the same conversation (text only, never audio or old screens), to
the provider the user picked. With the follow-up window, speech nobody addressed to Morse can
reach the brain if it passes the checks in 5; the window is short and visible, and the same is
true of a false wake today.

**Calls for Savi** (details and trade-offs in the research, §5). Decided 2026-12-09: the
recommended option of each.

1. Follow-up window: off · 5 s · **8 s** *(recommended)* · until a closer.
2. Talking over Morse: key, Esc and the wake word, now stop-and-listen · **plus voice barge-in
   with headphones, and the canceller during conversations so the wake word is heard over
   Morse on speakers** *(recommended)* · voice barge-in on speakers too, after hand test 3.
3. While the mic is open: **the pill keeps its shape with dimmed voice bars, no sound**
   *(recommended)* · plus a tick when it opens · plus ticks when it opens and closes.
4. History: 3 exchanges · **6, at most about 3,000 tokens** *(recommended)* · everything until
   the end (20 at most).
5. With the wake word off: **no open mic after a key-asked answer; pressing the key within the
   window continues the conversation** *(recommended)* · open the mic for the window.
6. Pictures: **stay up and extend while the conversation is open** *(recommended)* · clear
   each turn.
7. Speech in the window that isn't for Morse: decided on the Mac only · **on the Mac, then the
   brain may `[[pass]]`** *(recommended)*.

**Consequences.** Follow-ups and corrections take one breath instead of a wake and a question.
Each request grows by the history (a few hundred tokens a turn, mostly cached). The mic's
words can reach the brain for a few seconds after each answer, which is the change Savi has to
accept or refuse; the orange dot is already on whenever the wake word is. Voice barge-in on
speakers dips first, so a false trigger costs a 1.5 s dip, not the answer; its false-dip
rate is read from the log. Revisit if hand test 2 shows Morse answering a TV or another
person, if cached first tokens aren't faster, or if Apple's voice processing hurts Parakeet or
Smart Turn.
