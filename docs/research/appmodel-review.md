# AppModel architecture review and state-machine plan

Review from 2026-12-10, at `main` `00d21ca`. Scope: `App/AppModel/AppModel.swift` and the 13 `App/AppModel/AppModel+*.swift` extensions (14 files, 2,332 lines, zero unit tests), in context of `MorseKeys`, `MorsePipeline`, `MorseAgent/Conversation.swift`, `MorseWake/FollowUp.swift`, and `CLAUDE.md`. Read-only review; no code changed.

## Plain-English summary

Morse's core pieces—key triggers, speech transcription, routing, follow-up windows, and conversations—are already clean, well-tested modules inside `MorseKit`. The problem is the coordinator that glues them together in the app (`AppModel`): it tracks what Morse is doing across 65 separate mutable fields and 15 background tasks that have to be started, checked, and cancelled by hand in the right order across 14 files. Because those fields aren't tied together into one state machine, fast or overlapping actions—cancelling an answer and asking another question, pausing mid-sentence and continuing, hitting a key while a previous turn is still finishing, or using a lone modifier key—can leave Morse half-way between two states: pasting an old dictation on top of a new one, leaking a cancelled question's cloud request, speaking two things at once, poisoning a new conversation with a cancelled turn, or hijacking the Escape key while idle. Moving that coordination into one explicit, clock-free state machine inside `MorseKit` eliminates these races by construction and lets every interaction sequence be unit-tested in milliseconds without launching the app.

## Verification

A line-by-line check against `main` (`00d21ca`) classified each finding below:

- **Real:**
  - **1.2c** — Once `ask()` claims `speculation`, pressing Esc cancels `answering` but never cancels `EarlyAnswer`.
  - **2.2** — A lone-modifier chord stops an active answer on `.down` and leaves the conversation open without a follow-up window.
- **Partly real (mostly rare timing):**
  - **1.1, 1.2a, 1.3, 1.4, 1.5, 1.7, 1.8, 1.10, 1.11, 2.1, 2.5, 2.7** — Possible under narrow timing or specific settings paths, not everyday failures.
  - Note on **1.1**: the real route into `.problem` mid-`.working` is the wake listener failing to restart from `dictationEnded()` (`AppModel+Wake.swift:252, 66`), not `micFailed`.
- **Wrong (prevented by existing code, or no harm in practice):**
  - **1.2b** — `AssistantTurn` stops emitting events once cancelled (`Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift:286, 311, 325`).
  - **1.6** — The `audio` queue is serial, so the first canceller's `listener.use` resumes before the restart runs.
  - **1.9** — `fail` → `endConversation` → `closeWindow` always cancels `followUp` and clears `waitingForMore` (`AppModel+Problems.swift:10`, `AppModel+Conversation.swift:62-68, 120`).
  - **2.3, 2.4** — No harm in practice.
  - **2.6** — The follow-up pill does not accept clicks (`Packages/MorseKit/Sources/MorseCore/Pill.swift:112`, `clickArea` returns `nil` for `.followUp`).
- **Product decision in Section 3:** The transition table's `.idle(fw)` + `.pillClick` → `.ask` row would make the follow-up pill clickable. Today `Pill.clickArea` returns `nil` for `.followUp` so clicks pass through—treat that as a product change for Savi to approve, not a bug fix.

---

## 1. Broken state combinations (ranked most serious first)

`App/AppModel/AppModel.swift` holds 65 non-`DEBUG` mutable stored properties (71 including snapshot fields), including 15 optional `Task` handles (`slowCleanup`, `levels`, `timer`, `context`, `screen`, `answering`, `loadingVoice`, `ending`, `ahead.text`, `speculation.early`, `followUp`, `loadingEchoModel`, `cancellerWatch`, `cancellerReady`, `bargeIn`) plus untracked fire-and-forget `Task`s in `finish`, `judge`, `judgeBargeIn`, `say`, `startTimer`, and `watchSecureInput`.

Below are the concrete event sequences that break invariants, ranked by user impact and likelihood.

### Critical

#### 1.1 Stale `transcribe()` from take N can paste or ask during take N+1 (no `take` guard, no cancellation, no post-`await` check)
`finish(trimQuiet:)` dispatches transcription in an untracked `Task` (`App/AppModel/AppModel+Dictation.swift:136-141`). `transcribe()` checks `guard phase == .working` once at entry (`:166`), never checks `take`, is never cancelled, and has **no** phase or `take` guard after `await pipeline.run(...)` (`:180-212`).

**Sequence:**
1. Take 1 calls `finish(trimQuiet:)` (`AppModel+Dictation.swift:115`) -> `take == 1`, `phase = .working`. `transcribe()` starts and suspends inside `await pipeline.run(...)` (`:180`, e.g., slow cloud cleanup or transcription).
2. Either `micFailed(_:take:)` (`:91-98`, which explicitly permits `phase == .working`) or an unguarded `useWakeWord` error (`AppModel+Wake.swift:66`) calls `fail(.micWontStart)` -> `phase = .problem`.
3. Because `listen()` permits `phase == .problem` (`AppModel+Dictation.swift:17`), the user starts take 2 (`take == 2`, `phase = .listening` or `.working`).
4. Take 1's `pipeline.run(...)` returns (`:180`). With no post-`await` guard, it runs `paste(...)` or `ask(...)` (`:202-212`) on top of take 2, reading take 2's mutated `self.trace`, `self.frontApp`, `self.secureInput`, `self.passwordField`, and `self.start`, and clobbering `phase` to `.idle` or `.looking`.
5. Even without a failure before `:180`, if take 1 was still suspended at `await transcript?.value` (`:140`) while take 2 entered `.working`, `:166`'s `guard phase == .working` passes for take 1 and **two `transcribe()` calls run concurrently**.

#### 1.2 Cancelled assistant turn poisons the next conversation, drops Turn 2's barge-in, and leaks `EarlyAnswer` cloud streams
Three separate bugs in `App/AppModel/AppModel+Assistant.swift` trigger whenever a turn is interrupted and another starts before the cancelled `answering` task unwinds:

- **Cancelled turn written into a brand-new conversation (`AppModel+Assistant.swift:260-266`):**
  1. Turn 1 is answering in Conversation A (`speaker = S1`, `answering = T1`).
  2. User presses Esc -> `stopAnswer(ending: true)` (`:293-308`) cancels `T1` and calls `endConversation(.escape)` (`conversation = nil`). `self.speaker` is left as `S1`.
  3. Before `T1` finishes unwinding, user asks Turn 2 -> `ask()` creates Conversation B (`conversation = ConvB`, `self.speaker = S2`).
  4. `T1` unwinds and calls `answered(q1, answer: a1, ..., speaker: S1)` (`:260`). Line `:264` runs **before** `if self.speaker === speaker` (`:266`):
     `conversation?.add(question, answer, at: ...)` appends Turn 1's cancelled exchange—and overwrites `board` and `page`—into Conversation B.

- **Stale `.speaking` / `.sentence` callbacks corrupt Turn 2 (`AppModel+Assistant.swift:198-205`):**
  1. Turn 1 (`S1`) emits `.speaking` and `.sentence(words)` from `turn.run`, enqueuing MainActor `Task`s (`:199`, `:205`).
  2. User interrupts Turn 1 and starts Turn 2 (`S2`, `phase = .looking`).
  3. Turn 1's queued `.speaking` task runs: `:200` checks `guard self?.phase == .looking else { return }` **without** checking `self?.speaker === speaker`. It flips Turn 2 prematurely to `.answering` and calls `answerStarting(S1)` (`:202`), which starts `watchBargeIn(S1)`. On its first tick (`AppModel+BargeIn.swift:226`), `self.speaker === S1` fails and exits, leaving Turn 2 with no barge-in monitoring.
  4. Turn 1's `.sentence` task (`:205`) has no guard at all and appends Turn 1's words into Turn 2's `playing` array (used by `SelfWake` and speaker echo filtering).

- **Cancelled turn leaks a live `EarlyAnswer` cloud request (`AppModel+Assistant.swift:100-101, 157-169, 294`):**
  1. `speculate()` creates an unstructured `early = Task { ... EarlyAnswer(...) }` (`AppModel+Wake.swift:196-207`) and stores it in `speculation`.
  2. `ask()` claims `early` and sets `speculation = nil` (`AppModel+Assistant.swift:100-101`).
  3. Inside `answering`, line `:157` awaits `early?.value`. User presses Esc while `phase == .looking`.
  4. `stopAnswer()` calls `dropSpeculation()` (`:294`, no-op because `speculation` is already `nil`) and `answering?.cancel()` (`:295`, which does not cancel the unstructured `early` task).
  5. When `early?.value` resolves, the cancellation guard at `:164-169` returns **without** calling `await prepared?.answer.cancel()` (unlike the `passwordShowing()` path at `:103-104`). The cloud LLM stream keeps running to completion in the background.

#### 1.3 `say(_:)` and `startTimer()` speak while `phase == .idle`, cannot be stopped, and talk over a new turn
- **`say(_:)` (`AppModel+Assistant.swift:108-110, 343-353`):** When `passwordShowing()` triggers, `ask()` sets `phase = .idle` (`:108`) and calls `say(status)` (`:110`). `say()` assigns `self.speaker = speaker` with the comment `// so the key or Esc can stop it too` (`:345`) and launches an untracked `Task`. Because `phase` is `.idle`, `keyMonitor.catchEscape` is `false` and `handle(_:for:)` (`AppModel+Keys.swift:90`) only calls `stopAnswer()` when `phase == .looking || phase == .answering`. Pressing Esc or a key does **not** stop `say()`. If the user immediately starts a new question, `ask()` overwrites `self.speaker` (`:129`) without stopping the old speaker, so **both voices speak simultaneously**.
- **`startTimer()` (`AppModel+Actions.swift:85-101`):** Checks `guard phase == .idle` (`:95`), then plays TTS on a local, unstored `Speaker()` while `phase` remains `.idle`. If the user starts dictating or asking while the timer speaks, the timer keeps talking into the mic with no way to stop it.

### High

#### 1.4 `judge()` fires `speculate()` on stale pauses and across takes (sends half-questions or Take 1's question during Take 2)
`judge(_:pause:)` (`AppModel+Wake.swift:156-180`) spawns an untracked `Task` (`:160`) with no `take` ID and no check that the pause is still current before calling `speculate()`:

- **Within one take (user resumed talking):**
  1. User pauses at `pause = 0`; `watchEnding` calls `judge(window, pause: 0)` (`:143`).
  2. User resumes talking; `DictationEnd.heard` increments `pauses` to `1` (`DictationEnd.swift:99`).
  3. `judge` finishes: `end.judged(complete: true, pause: 0, ...)` (`:172`) sees `0 != 1` and returns `nil`.
  4. Line `:175` checks `if complete, action != .finish`—**not** `pause == end.pause`—and calls `speculate(heard, pause: 0)` (`:176`), launching a cloud LLM request with an incomplete sentence while the user is still speaking. (It is only dropped on the next 100 ms `watchEnding` tick at `:140`, after the HTTP request has already left.)

- **Across two takes:**
  1. Take 1 pauses at `pause = 0` and starts `judge`. User cancels Take 1 and starts Take 2 (`phase == .listening`, fresh `dictationEnd` also at `pause == 0`).
  2. Take 1's untracked `judge` finishes. Line `:163` (`guard phase == .listening, var end = dictationEnd`) passes for Take 2. Take 1's transcript is fed into `speculate()` (or `end.judged`) during Take 2.

- **Un-cancelled `ahead` tasks:** `watchEnding()` (`:126`) and `stopWatchingEnding()` (`:239`) set `ahead = nil` without calling `ahead?.text.cancel()`, leaving old transcriptions contending for the speech engine with the real `transcribe()`.

#### 1.5 `ask()` starts the echo canceller before `joinConversation()` expires the old conversation—tearing down the canceller mid-turn
Look at `AppModel+Assistant.swift:127-132`:
```swift
startCanceller()                                                          // :127
let speaker = makeSpeaker()                                               // :128
self.speaker = speaker                                                    // :129
let continuing = conversation?.over(at: ...) == nil && conversation != nil // :131
let joined = joinConversation()                                           // :132
```
**Sequence:**
1. Conversation reaches 20 exchanges (`Conversation.longest`, `Conversation.swift:17, 79`) or 300 s idle (`:19, 78`), with `canceller != nil` still active.
2. Turn 21 calls `ask()`. `:127` `startCanceller()` sees `canceller != nil` (`AppModel+BargeIn.swift:45`) and returns early.
3. `:128` `makeSpeaker()` binds `speaker` to the existing `cancellerSlot`.
4. `:132` `joinConversation()` (`AppModel+Conversation.swift:20`) sees `open.over(at:) == .full` (or `.idle`) and calls `endConversation(.full)` -> `stopCanceller()` (`AppModel+BargeIn.swift:120-135`), which queues `listener?.use(nil)` and nils `canceller` and `cancellerSlot`.
5. Result: Turn 21 runs with **no echo canceller**, while its `speaker` holds a `CancellerSlot` whose `slot.audio` still points to the torn-down `ConversationAudio` instance.

#### 1.6 `startCanceller()` / `stopCanceller()` race kills the next conversation's dead-mic watchdog
In `AppModel+BargeIn.swift:70-90`:
1. Conversation A calls `startCanceller()` -> `Task1` sets `self.canceller = chosen1` (`:71`) and suspends at `await withCheckedContinuation { audio.async { listener.use(chosen1) } }` (`:74-76`).
2. User presses Esc -> `stopCanceller()` (`:120-135`) sets `cancellerReady = nil` (without `.cancel()`), `cancellerSlot = nil`, `canceller = nil`, and queues `listener?.use(nil)`.
3. Conversation B immediately starts -> `startCanceller()` sets up `chosen2` and starts `cancellerWatch` for `chosen2`.
4. `Task1` resumes with `on == true` and executes `:89`: `if on { self.watchCanceller(source, listener: listener) }`—**without checking `self.canceller === source`** (unlike `:83` which checks it for `!on`).
5. `watchCanceller` immediately cancels Conversation B's `cancellerWatch` (`:149`), then exits on its first 250 ms tick (`:153`, `self.canceller !== chosen1`). Conversation B now runs with **no dead-mic / model-failure watchdog**.

#### 1.7 `useWakeWord` failure clobbers any active phase without stopping recording or answering
`useWakeWord(asking:)` (`AppModel+Wake.swift:61-68`) runs `listener?.start()` on `audio.async`. On error, line `:66` calls `self?.fail(.micWontStart, detail: message)` with no `self?.wakeListener === listener` check and no `phase` guard. If the user is in `.listening`, `.working`, `.looking`, or `.answering`, `fail()` sets `phase = .problem` and calls `endConversation(.failed)` without stopping `recorder`, cancelling `answering`, resetting `trigger`, or releasing Esc.

### Medium

#### 1.8 `cancel()` leaves Esc globally hijacked and `timer` running when called from `useAskKeys()`
`cancel()` (`AppModel+Dictation.swift:101-111`) does not call `keyMonitor.catchEscape(false)` or `timer?.cancel()` (relying on `handle(_:for:)` to do so at lines `:132-133`).
**Sequence:**
1. User is in a hands-free assistant take (`taking == .ask`, `askTrigger.isListening == true`, `catchEscape(true)`, `timer` active).
2. User turns off the assistant in Settings -> `useAssistant()` -> `useAskKeys()` (`AppModel+Keys.swift:75-79`) calls `cancel()` (`:76`) without cancelling `timer` or clearing `catchEscape`.
3. Result: Esc remains swallowed globally by Morse while idle (`phase == .idle`) until the next Morse key event, and the stale `timer` fires `.sound(...)` up to 1 s later.

#### 1.9 `followUp` task can die leaving `waitingForMore == true` permanently, or silently dismiss a `.problem`
- In `openWindow()` (`AppModel+Conversation.swift:37-58`), line `:40` guards `phase == .idle || phase == .problem else { return }`.
  1. If a problem occurs while the follow-up window is open (`waitingForMore == true`), `followUp` stays alive; any ambient speech triggers `followedUp()` -> `handle(.wake)` -> `listen()`, which accepts `phase == .problem` (`AppModel+Dictation.swift:17`) and silently dismisses the problem.
  2. If the user clicks ✕ (`dismissProblem()`, `AppModel+Problems.swift:62-72`) when `speechModels.engine == nil`, `phase` becomes `.loading` (`:66`). On the next 100 ms tick, `followUp` exits at `:40` **without** clearing `waitingForMore`. Once idle again, `showPill()` (`AppModel+Pill.swift:14`) checks `waitingForMore ? .followUp : .idle` and displays the follow-up pill with no listener running.

#### 1.10 `stopWakeWord()` leaves `canceller` and `cancellerWatch` attached to a stopped `WakeListener`
Turning off the wake word mid-conversation calls `stopWakeWord()` (`AppModel+Wake.swift:71-75`), which nils `wakeListener` and queues `listener.stop()`, but never calls `stopCanceller()`. `canceller`, `cancellerSlot`, and `cancellerWatch` remain live against the stopped listener until the conversation ends.

#### 1.11 Leaked `speculation`, `context`, and `screen` tasks on early returns / `cancel()` / `micFailed()`
- `micFailed(_:take:)` (`AppModel+Dictation.swift:91-98`) and the early-return guard in `transcribe()` (`:166`) do not call `dropSpeculation()`.
- `cancel()` (`:101-111`) does not cancel `context` or `screen`.

---

## 2. Risky paths in `handle(_:for:)`

`handle(_:for:)` (`App/AppModel/AppModel+Keys.swift:87-136`) is called from 6 entry points (`KeyMonitor.onEvent`, `pill.onClick`, `schedule()` timer, `heard(_ wake:)`, `followedUp(since:)`, `endOnPause()`, plus itself recursively) and mixes answer interruption, cross-action switching, trigger state management, command execution, and Esc/timer/pill side effects in one 50-line function.

| Rank | Path (file:line) | What goes wrong |
|---|---|---|
| **1 (Critical)** | **Lone-modifier `.down` while `.working` -> `.looking` leaves `Trigger` permanently stuck** (`AppModel+Keys.swift:90-100, 116`; `Trigger.swift:107-112`) | User presses a lone modifier (e.g., Right ⌥) during `.working`. `Trigger` enters `.pressing(listening: false)` and returns `[]` (so `listen()` isn't called to reject it). Before the 0.3 s `.tick`, `transcribe()` finishes and moves `phase` to `.looking`. Both `.tick` and `.up` now hit `default: return` at `:97` and are dropped. After the answer ends, the trigger is stuck in `.pressing`: the next `.down` is ignored and `.up` unexpectedly starts hands-free. |
| **2 (High)** | **Lone-modifier `.down` while `.looking`/`.answering` stops the answer before knowing it isn't a chord, and orphans the conversation** (`AppModel+Keys.swift:90-100, 116`) | Pressing a lone modifier while Morse speaks calls `stopAnswer()` immediately (`:92`), setting `phase = .idle` without calling `openWindow()`. Because `lone == true`, `trigger.handle(.down)` returns `[]` (`phase` stays `.idle`). If the user actually typed a chord (`.interrupted`, e.g., ⌥E), Morse already cut off its own answer and left `conversation`, `canceller`, `board`, and `page` open with no follow-up window until the 300 s idle timeout. The same orphan happens if the user presses the **dictation** key while answering and `listen()` fails (`micAllowed() == false` or lone-key chord): `:92` called `stopAnswer(ending: false)`, leaving the conversation alive. |
| **3 (High)** | **Recursive `return handle(.click)` on second press of switched key fails for hold-to-talk and leaves `.up` dangling** (`AppModel+Keys.swift:103-111`; `Trigger.swift:138-145`) | User holds dictation key (`taking == .dictate`, `state == .holding`), presses assistant key once -> `switchTake(to: .ask)` (`:109`). Pressing assistant key again hits `:110` `return handle(.click)`. In `Trigger`, `.click` is only handled in `.idle` and `.handsFree`, so in `.holding`, `.pressing`, or `.stopping` it is a silent no-op. In `.handsFree`, `.click` finishes on key-down, and the subsequent `.up` arrives in `.working` (where `listening == false`), mutating `taking` and resetting the trigger at `:112-113`. |
| **4 (High)** | **`Trigger.handle` returning two commands `[.finish, .listen]` silently eats the new press** (`AppModel+Keys.swift:121-127`; `Trigger.swift:101, 177-179`) | If a hands-free take expires (`silenceLimit` reached) on the same event as a `.down` (combo key), `.click`, or `.wake`, `Trigger.handle` runs `expire()` (`[.finish]`) and then the event (`[.listen]`), returning `[.finish, .listen]`. The loop calls `finish()` (`phase = .working`), then `listen()`, which rejects because `phase != .idle` and calls `trigger.reset()`—eating the user's held key. |
| **5 (Medium)** | **`taking` and `start` desync after `switchTake`** (`AppModel.swift:136-141`; `AppModel+Keys.swift:76, 141-158`) | `taking` tracks which action's `Trigger` owns the physical key; `start` tracks whether the take will dictate or ask. After starting with the dictation key and switching to `.ask`, `taking == .dictate` while `start == .assistantKey`. Turning off the assistant calls `useAskKeys()` (`:76`: `if taking == .ask, askTrigger.isListening { cancel() }`), which misses the switched take and lets it run into an error at `ask()`. |
| **6 (Medium)** | **Clicking the follow-up pill starts a dictation and kills the conversation** (`AppModel+Keys.swift:102`; `AppModel+Pill.swift:22`) | When `waitingForMore == true` (`phase == .idle`), the pill displays the assistant's follow-up state (`pill.asking == true`). Clicking the pill runs `:102`: `event == .click && !listening ? .dictate : taking`, forcing `.dictate` and calling `endConversation(.dictation)` in `listen()`. |
| **7 (Medium)** | **`handle(.ended)` during `.stopping` kills end-of-turn watching** (`AppModel+Wake.swift:142`; `Trigger.swift:142`) | If Smart Turn / 2 s pause calls `endOnPause()` -> `handle(.ended)` while the user is pressing down the tap key (`Trigger.State.stopping`), `Trigger` ignores `.ended` (only handled in `.handsFree`). Because `watchEnding` already returned at `:142`, if the tap key is then interrupted, recording stays in `.handsFree` with no end-of-turn watcher. |

---

## 3. Target shape: one explicit state machine in `Packages/MorseKit`

### Design principles (matching existing `MorseKit` style)
`Trigger`, `DictationEnd`, `FollowUp`, and `Conversation` already prove the right pattern for this repo: **pure, clock-free, `Sendable` structs** with `mutating func handle(_ event: Event, at time: Double) -> [Effect]`. Extending that exact pattern to the whole session controller gives us:

1. **Illegal states unrepresentable:** Per-take fields (`start`, `woke`, `pendingWake`, `pendingFollowUp`, `dictationEnd`, `ahead`, `preparedToAnswer`, `speculation`) move into associated values of `.listening` / `.working`. Per-turn fields (`playing`, `early` ownership) move into `.looking` / `.answering`. `waitingForMore` disappears—it is derived from `.idle(followUp: .some(_))`.
2. **Generation tokens on every async boundary:** `TakeID`, `TurnID`, and `CancellerID` (monotonic `UInt64` counters owned by the state machine). Every async completion event carries its ID; any stale callback is dropped in one line at the top of the reducer.
3. **No recursion, no `didSet` side effects:** `handle(_:at:)` is a single flat `switch (state.phase, event)` that returns `[Effect]`. `AppModel` becomes a thin `@MainActor` effect interpreter that owns the `Task` handles (grouped by scope: `takeTasks`, `turnTasks`, `cancellerTask`, `followUpTask`) and hardware/UI objects (`Recorder`, `KeyMonitor`, `WakeListener`, `Speaker`, `PillPanel`, overlays).
4. **Module boundary:** New target `MorseSession` in `Packages/MorseKit/Sources/MorseSession/` depending only on `MorseCore`, `MorseKeys`, `MorsePipeline`, `MorseWake`, and `MorseAgent` (zero AppKit/AVFoundation imports, respecting `scripts/guards.sh` and the 400-line file-size ratchet). Adding a target is a module-boundary decision, so it gets a short ADR per `CLAUDE.md`.

### State model

```swift
public struct Session: Sendable {
    public var phase: Phase = .loading
    public var triggers: TriggerPair          // dictate + ask Trigger, active Action
    public var conversation: Conversation?    // nil outside a conversation
    public var canceller: CancellerState = .off
    public var config: Config                 // assistantOn, wakeWordOn, hasEngine, earlyQuestionsOn
    public var nextID: UInt64 = 0             // issues TakeID, TurnID, CancellerID
}

public enum Phase: Sendable {
    case loading
    case idle(followUp: FollowUpWindow?)      // non-nil only when conversation != nil
    case listening(Take)                      // id, keyAction, intent, woke, endDetector, aheadPause, speculation
    case working(Working)                     // id, intent, woke, slowCleanupShown, speculation
    case looking(AssistantRun)                // turnID, question, hasEarly
    case answering(AssistantRun)              // turnID, question, playing: [String]
    case problem(Problem)
}

public enum CancellerState: Sendable {
    case off
    case starting(CancellerID)
    case running(CancellerID)
    case disabledForRun                       // mic went silent for 2 s
}
```

### State diagram

```
                      engineReady
         ┌───────────┐───────────►┌───────────────────────┐◄────────────────────┐
         │ .loading  │            │ .idle(followUp: ...)  │                     │
         └───────────┘            └───────────────────────┘                     │
               │                    ▲  │        ▲                               │
         engineFailed               │  │        │ skip / paste /                │
               ▼            dismiss │  │ key /  │ cancel / stop                 │
         ┌───────────┐──────────────┘  │ wake / │                               │
         │ .problem  │◄────────────────┼────────┼───────────────────────┐       │
         └───────────┘   fail (any)    │ follow │                       │       │
               │                       ▼        │                       │       │
               │ key / wake      ┌───────────┐  │                       │       │
               └────────────────►│.listening │──┘ cancel / micFailed    │       │
                                 │  (Take)   │                          │       │
                                 └───────────┘                          │       │
                                       │ finish (key/click/ended/limit) │       │
                                       ▼                                │       │
                                 ┌───────────┐                          │       │
                                 │ .working  │──────────────────────────┘       │
                                 │ (Working) │  skip / paste / error            │
                                 └───────────┘                                  │
                                       │ routed(.ask) (not closer/private)      │
                                       ▼                                        │
                                 ┌───────────┐  stopAnswer (key/wake/click/Esc) │
                                 │ .looking  │──────────────────────────────────┤
                                 │(TurnID)   │                                  │
                                 └───────────┘                                  │
                                       │ answerSpeaking(TurnID)                 │
                                       ▼                                        │
                                 ┌───────────┐  answerFinished(TurnID)          │
                                 │.answering │──────────────────────────────────┘
                                 │(TurnID)   │  (opens followUp window if !passed && !error && !stopped)
                                 └───────────┘
```

### Core transition table

| Current `phase` | `Event` | Guard / Condition | Next `phase` | Key `Effect`s emitted |
|---|---|---|---|---|
| `.loading` | `.engineReady` | — | `.idle(followUp: nil)` | `.syncWakeWord`, `.syncAskKeys`, `.checkKeyAccess` |
| `.loading` | `.engineFailed(p)` | — | `.problem(p)` | `.updatePill` |
| `.idle(fw)` | `.key(ev, act)` | Trigger emits `.listen` & mic allowed | `.listening(Take(id, act, ...))` | `.stopFollowUpPoll`, (if dictate: `.endConversation(.dictation)`), `.startRecording(id, ...)`, `.lookUpContext(id)`, (if ask: `.prepareToAnswer(id)`), `.catchEscape(true)` |
| `.idle(fw)` | `.pillClick` | `fw != nil` -> `.ask`; else `.dictate` | `.listening(Take(...))` | Same as `.key` for resolved action *(Note: **product change for Savi**, not a bug fix—today `Pill.clickArea` returns `nil` for `.followUp` so clicks pass through; keep clicks ignored during `fw != nil` unless Savi wants the follow-up pill clickable.)* |
| `.idle(fw)` | `.wake(w)` / `.followUpSpeech(ago)` | `triggers` not listening | `.listening(Take(id, .ask, ...))` | `.stopFollowUpPoll`, `.playWakeTone` (wake only), `.startRecording(id, ...)`, `.startEndingPoll(id)`, `.prepareToAnswer(id)`, `.catchEscape(true)` |
| `.idle(.some(fw))` | `.followUpSlice(loud, frontChanged)` | `frontChanged` or `fw.heard == .expire` | `.idle(followUp: nil)` | `.endConversation(.frontApp \| .windowPassed)`, `.stopCanceller`, `.stopFollowUpPoll` |
| `.listening(t)` | `.key(.down, other)` | `other != t.keyAction` & `(other == .ask) != t.intent.asks` | `.listening(t with switched intent)` | If switching to `.ask`: `.prepareToAnswer(t.id)`, `.startEndingPoll(t.id)`. If `.dictate`: `.cancelSpeculation`, `.endConversation(.dictation)`, (if not woken: `.stopEndingPoll`) |
| `.listening(t)` | `.key(.down, other)` | `other != t.keyAction` & already switched & `t.handsFree` | `.working(Working(t))` | Explicit finish (no recursive `handle(.click)`!): `.stopRecording(t.id, trimQuiet: true)`, `.stopEndingPoll`, `.catchEscape(false)` |
| `.listening(t)` | `.key(ev, t.keyAction)` / `.pillClick` / `.ended` / `.triggerTick` | Trigger emits `.finish` (also accepts `.ended` in `.stopping`!) | `.working(Working(t))` | `.stopRecording(t.id, trimQuiet: handsFree)`, `.stopEndingPoll`, `.catchEscape(false)`. (If Trigger also emitted `.listen` on same tick, ignore second command while `.working`.) |
| `.listening(t)` | `.escape` / Trigger `.discard` | — | `.idle(followUp: nil)` | `.cancelTakeTasks(t.id)`, `.cancelRecording(t.id)`, `.cancelSpeculation`, `.endConversation(.escape)`, `.catchEscape(false)` |
| `.listening(t)` | `.turnJudged(id, pause, complete, heard)` | `id == t.id && pause == t.endDetector.pause` | `.listening(t)` or `.working(t)` | If `complete` & not finished & `earlyQuestionsOn`: `.startSpeculation(id, pause, q)`. If finished: transition to `.working`. (Stale `id` or `pause` ignored!) |
| `.listening(t)` / `.working(w)` | `.micFailed(id, msg)` | `id == current.id` | `.problem(.micWontStart)` | `.cancelTakeTasks(id)`, `.cancelSpeculation`, `.endConversation(.failed)`, `.catchEscape(false)` |
| `.working(w)` | `.transcribed(id, .paste(text))` | `id == w.id` | `.idle(followUp: nil)` | `.cancelSpeculation`, `.paste(text, ...)` |
| `.working(w)` | `.transcribed(id, .skip(why))` | `id == w.id` | `.idle(followUp: ...)` or `.problem(.noSound)` | `.cancelSpeculation`, (if `conversation != nil` & not micBlocked: `.startFollowUpPoll`) |
| `.working(w)` | `.transcribed(id, .ask(q))` | `id == w.id` & not private & not closer | `.looking(AssistantRun(turnID, q, ...))` | First `joinConversation` (if expired -> `.stopCanceller`), **then** `.startCanceller(cid)` (fixes ordering!), `.startAnswer(turnID, q, useEarly)`, `.catchEscape(true)` |
| `.working(w)` | `.key(.down, _)` | Lone modifier pressed while `.working` | `.working(w)` | **Do not** arm `Trigger` while `.working` (prevents stuck `.pressing` state!) |
| `.looking(r)` | `.answerSpeaking(id)` | `id == r.turnID` | `.answering(r)` | `.startBargeIn(id)`, `.setWakeThreshold(SelfWake.whilePlaying)` |
| `.looking(r)` / `.answering(r)` | `.answerSentence(id, words)` | `id == r.turnID` | Same (`playing` updated) | None |
| `.looking(r)` / `.answering(r)` | `.answerFinished(id, ans)` | `id == r.turnID` | `.idle(followUp: ...)` | Only when `id == r.turnID`: append to `conversation`, `.stopBargeIn`, `.catchEscape(false)`, `.saveHistory`, open follow-up window if `!ans.passed && ans.error == nil && !ans.stopped`. (Stale `id` never touches `conversation`!) |
| `.looking(r)` / `.answering(r)` | `.escape` | — | `.idle(followUp: nil)` | `.cancelTurnTasks(r.turnID)` (cancels `early` + `answering` + `speaker`), `.endConversation(.escape)`, `.stopCanceller`, `.catchEscape(false)` |
| `.looking(r)` / `.answering(r)` | `.pillClick` / `.bargeInVerdict(id, .closer, _)` | `id == r.turnID` | `.idle(followUp: FollowUpWindow)` | `.cancelTurnTasks(r.turnID)`, `.startFollowUpPoll`, `.catchEscape(false)` |
| `.looking(r)` / `.answering(r)` | `.key(.down, act)` / `.wake(w)` / `.bargeInVerdict(id, .question, ago)` | For lone key: wait until non-chord or open follow-up on `.interrupted` | `.listening(Take(...))` (or `.idle(followUp)` if lone-key pending) | `.cancelTurnTasks(r.turnID)`, (if `act == .dictate`: `.endConversation(.dictation)`), start listening |
| Any | `.cancellerStarted(cid, ok)` | `canceller == .starting(cid)` | `canceller = ok ? .running(cid) : .off` | If `ok`: `.startCancellerWatch(cid)`. (Stale `cid` ignored—never kills a newer watch!) |
| Any | `.wakeWordToggled(false)` | — | `canceller = .off` | `.stopWakeWord`, `.stopCanceller`, `.stopFollowUpPoll` |
| `.problem(_)` | `.problemDismissed` | — | `config.hasEngine ? .idle(nil) : .loading` | `.stopFollowUpPoll`, `.updatePill` |

---

## 4. Migration plan (4 small steps, each shippable and passing `just check`)

Each step keeps the app building, passes `just check` on macOS, and leaves Morse fully functional if work stops after it.

### Step 1: Add generation tokens and scoped task cancellation inside `AppModel` (bug-fix PR, no new module)
- Add `takeID`, `turnID`, and `cancellerID` counters on `AppModel`, and pass them into `transcribe`, `judge`, `speculate`, `ask` (`.speaking`, `.sentence`, `answered`), and `startCanceller`.
- Fix the immediate high-severity bugs in place:
  - Guard `transcribe` before and after `await pipeline.run` on `takeID`; store `transcribeTask` and cancel on `cancel()` / `micFailed()`.
  - Cancel `prepared?.answer` on cancellation in `ask()`; move `conversation?.add(...)` inside `if self.speaker === speaker`; guard `.speaking` and `.sentence` on `self?.speaker === speaker`.
  - Guard `speculate()` in `judge()` with `pause == end.pause` and `takeID == self.take`; cancel previous `ahead?.text` in `watchEnding()` and `stopWatchingEnding()`.
  - Call `joinConversation()` **before** `startCanceller()` and `makeSpeaker()` in `ask()`.
  - Guard `watchCanceller` in `startCanceller()` with `self.canceller === source`; cancel `cancellerReady` in `stopCanceller()` and call `stopCanceller()` in `stopWakeWord()`.
  - Have `cancel()` clear `timer` and `keyMonitor.catchEscape(false)`; guard `useWakeWord`'s error callback on `self?.wakeListener === listener`.
- **Risk:** Very low. Zero architecture churn, fixes bugs 1.1–1.11 immediately.

### Step 2: Introduce `MorseSession` target in `Packages/MorseKit` for keys, triggers, and dictation lifecycle
- Write a short ADR (per `CLAUDE.md` module-boundary rule) and add `MorseSession` to `Packages/MorseKit/Package.swift` (depending on `MorseCore`, `MorseKeys`, `MorsePipeline`, `MorseWake`, `MorseAgent`).
- Implement `Session`, `Phase` (`.loading`, `.idle`, `.listening`, `.working`, `.problem`), `Event`, and `Effect` covering `handle(_:for:)`, `switchTake`, `listen`, `finish`, `cancel`, `micFailed`, and `transcribed` (dictation path).
- Delete the recursive `handle(.click)` path; reject lone-key arming while `.working`; handle `.ended` during `.stopping` (or make `Trigger` handle it).
- Add Swift Testing suites in `MorseKitTests` replaying every key/trigger/switchTake/stale-transcribe sequence with a fake clock.
- Wire `AppModel+Keys.swift` and `AppModel+Dictation.swift` to delegate to `Session` and execute its `[Effect]`.

### Step 3: Move assistant turn, conversation, follow-up, speculation, and canceller state into `MorseSession`
- Add `.looking`, `.answering`, `FollowUpWindow`, `Speculation`, and `CancellerState` to `Session`.
- Replace `waitingForMore`, `pendingWake`, `pendingFollowUp`, `preparedToAnswer`, `playing`, and the duplicated `stopAnswer()` / `endConversation()` / `openWindow()` guards in `AppModel+Assistant.swift`, `AppModel+BargeIn.swift`, `AppModel+Conversation.swift`, and `AppModel+Wake.swift` with `Session` transitions.
- Make `say(_:)` and `startTimer()` go through a tracked cancellable speaker effect (or `.answering` sub-state) so they can never talk over a new turn.
- Add Swift Testing suites covering every race from Section 1 (cancelled turn + new conversation, stale `.speaking`, early-speculation drop, Turn 21 conversation expiry + canceller, barge-in + follow-up + lone-key chords).

### Step 4: Slim `AppModel` to an effect interpreter + UI projection
- Group `AppModel`'s remaining `Task` handles into scope bags (`takeTasks`, `turnTasks`, `cancellerTask`, `followUpTask`) driven solely by `Session.Effect`.
- Derive `phase`, `status`, `mark`, `currentProblem`, and pill state directly from `session` (removing `phase.didSet` side effects).
- Update `scripts/file-size-limits.txt` (`scripts/file-size-ratchet.sh --update`) and `docs/README.md` / `CLAUDE.md` Layout table to reflect `MorseSession`.
