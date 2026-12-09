# Starting Morse: one way in for dictation, one for the assistant

Written 2026-12-09 for Savi's question: "Hey Jarvis" can start dictation and the dictation key
can't start the assistant, which muddles the two. Decision:
[ADR 0037](../adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md), accepted by Savi
on 2026-12-09 with all six calls as recommended, except the one-time pill hint in §5 (dropped:
no hints). Product pages were read the same day; anything not on an official page is marked
**(unverified)**.

## What happens today

ADR 0024's `Route` takes three starts:

| Start | Goes to |
|---|---|
| Dictation key, ⌥Space (hold or tap; user can change it) | Always dictation |
| Assistant key, ⌥⇧Space (hold or tap; **fixed**, registered only while a brain is picked) | Always the assistant |
| Wake word ("Hey Jarvis", behind the `wakeWordTesting` switch) | "ask …" → assistant; "type …" → dictation; otherwise a focused text field → dictation, nothing focused → assistant |

What makes it muddled:

- **The wake word's meaning depends on where the cursor is.** The same "Hey Jarvis, what's
  this error?" is answered while reading a page and pasted while Claude Code is in front.
  Nothing on screen says which it'll be until it's done.
- **The wake toggle sits under Keys and says "to start dictating"**, but with a brain picked
  it mostly asks. With the assistant off it only dictates.
- **The assistant key can't be changed or seen** in Settings → Keys; it's named in one line
  on the Assistant page.
- **The two keys share one `Trigger`.** The assistant key borrows the dictation key's trigger
  while it listens, so ⌥Space pressed during a question acts on the question.
- **The pill and sound are the same for both.** The voice bars look the same whether Morse
  will paste or answer.
- **Onboarding knows only dictation.** The setup page has one key and "Hold ⌥Space and say
  anything."

## How others split them

| Product | Dictation | Assistant / commands | Wake word |
|---|---|---|---|
| macOS | Dictation: a key you pick (🌐 or the mic key, or a key pressed twice) | Siri: its own shortcut, or holding the mic key | "Siri" / "Hey Siri" is Siri only, never dictation |
| Wispr Flow | Hold Fn; Fn+Space hands-free | Command Mode: its own key, Fn+Ctrl by default, double-press to lock; off by default ([docs](https://docs.wisprflow.ai/articles/4816967992-how-to-use-command-mode)) | "Hey Flow" prefix goes to commands (ADR 0024's research) |
| Superwhisper | A global key runs the active mode | Each mode can have its own key ([docs](https://superwhisper.com/docs/modes/switching-modes)); ⌥⇧K cycles modes | None |
| ChatGPT desktop | None | ⌥Space opens the companion window ([OpenAI](https://help.openai.com/en/articles/9703738-macos-app-faq)); voice is a button in it | None |
| Raycast AI | None | Quick AI on a hotkey the user sets **(unverified default)** | None |

The pattern: **dictation gets a key, the assistant gets its own key, and a wake word, where
there is one, belongs to the assistant.** Apple is the clearest case: the mic key taps to
dictate and holds for Siri, and "Hey Siri" never types. Nobody we found routes a wake word by
where the cursor is.

Two facts for keys: ChatGPT's companion window uses ⌥Space, the same as Morse's dictation
key, and Alfred and Raycast are commonly set to ⌥Space too **(unverified defaults)**. This
is true today already; the proposal doesn't change it but makes the fix one click.

## The mental model

> **Dictation is a key. The assistant is a voice, or a key.**

- Press the dictation key: what you say is typed where the cursor is. Always.
- Say "Hey Jarvis", or press the assistant key: what you say is a question, answered out
  loud. Always.
- Nothing depends on what's focused, and nothing depends on the words. "Ask" said after the
  wake word is still dropped, so the old habit doesn't end up in the question.

This also matches the privacy rule ADR 0024 leaned on: the worse mistake is sending a
dictation to a cloud model. Under the new rule a key dictation can never reach a model, and
a spoken "Hey Jarvis" is a clear choice to talk to one.

## Decisions, with options

### 1. The wake word with the assistant off

- **A. The wake word is part of the assistant (recommended).** Its toggle moves to the
  assistant's settings, "Listen for “Hey Jarvis”", and only listens while a brain is
  picked. Turn the assistant off and the mic closes (the orange dot goes). The saved choice
  stays, so turning the assistant back on resumes listening. It's the simplest rule and the
  strongest privacy story: the mic is never open all day for a feature that can't answer.
- B. Keep listening, but a wake with no brain shows the "Pick a model for the assistant"
  problem. Mic open for nothing; just an error that teaches.
- C. Keep wake-to-dictate as an opt-in. Brings back the muddle Savi wants gone, as a second
  meaning of the same phrase.

### 2. "Hey Jarvis, type …"

- **A. Drop it (recommended).** One rule, no exceptions to learn. The wake listener only
  starts questions.
- B. Keep it as the one explicit way to dictate by voice. It's explicit, so it doesn't muddle
  the way the focus rule did, and it's the only fully hands-free dictation path (see
  Accessibility). Cost: a second meaning of the phrase, and Smart Turn's quick end must be
  turned off for those turns (it's tuned for questions).

  If hands-free dictation is wanted later, the better home is a capability inside the
  assistant ("Hey Jarvis, write this into the message: …"), decided by the
  `morse-capabilities` work, with the text kept on the Mac.

### 3. Keys and their defaults

- **Keep ⌥Space for dictation and ⌥⇧Space for the assistant (recommended).** Existing users
  keep their muscle memory; the assistant's key is dictation's plus ⇧, which is easy to
  remember and easy to reach from a held ⌥.
- Both keys get the same model: one key that holds (push-to-talk) or taps (hands-free), or
  separate hold and tap keys. A lone modifier (right ⌥, right ⌘, 🌐 Fn) works for either.
- **Hold vs tap for questions.** Hold is the fastest way to ask: letting go ends the
  question at once. Tap today runs until a second tap or 2 minutes of silence. Recommended:
  a tapped question ends the way a woken one does (Smart Turn hears it finished, ADR 0035),
  and a second tap still ends it at once.
- **Not offered:** the mic key (F5) and 🌐 pressed twice. They're macOS's own and can't be
  caught without Input Monitoring. 🌐 alone works today as a lone modifier, with the existing
  line pointing at "Press 🌐 key to → Do Nothing".

### 4. Changing keys: one recorder per action, checked against the others

Settings → Keys gets two sections, **Dictation** and **Assistant**, each with the recorder
field dictation has today (and the hold/tap split). The assistant section also holds the
wake word toggle (moved from under Dictation). With no brain picked, the Assistant section
is greyed out with one line: "Pick a model in Assistant to use these." Keys stay in one
page so the user sees every way in side by side, which is where a clash shows.

A new shortcut is refused, with a beep and one line under the field for a few seconds, when:

| Clash | Line |
|---|---|
| The other action already uses it (any of its hold/tap/one keys) | "That's the dictation key." / "That's the assistant key." |
| macOS uses it (read from the system's own hotkey list, `CopySymbolicHotKeys`; no prompt) | "macOS uses ⌃Space for input sources." |
| A plain key or ⇧+key (exists today) | beep only |

Other apps' hotkeys (ChatGPT's ⌥Space) can't be listed: macOS doesn't expose them, and
`RegisterEventHotKey` doesn't fail when another app holds the same combination. That case
goes in `docs/troubleshooting.md` ("If the key does nothing, another app may hold it"), not in
the UI.

A lone modifier used by one action and contained in the other's combination (right ⌥ for
dictation, ⌥⇧Space for the assistant) is fine: a lone key only counts when nothing else is
pressed with it (`LoneKey`).

### 5. What a new user sees

- **Setup stays about dictation.** The assistant needs a brain (a key, a provider), so it
  can't work on first launch. Setup copy loses nothing and gains nothing.
- **The assistant introduces itself when a brain is picked.** The Assistant page's line
  becomes: "Ask with ⌥⇧Space, or say “Hey Jarvis” when listening is on. Morse answers out
  loud; press the key or Esc to stop it." A one-time pill hint was proposed here; Savi
  dropped it (no hints), so the Assistant page naming the key is the introduction.
- **Keys footer** for the assistant: "Hold the key to ask until you let go. Tap it to ask
  hands-free; Morse stops listening when you're done."
- **Wake toggle footer**: "The orange mic dot stays on while Morse listens for it."
  (unchanged)

### 6. Moving existing users over

- `dictateKeys` is untouched: dictation works exactly as before.
- The assistant's key moves into a new `askKeys` setting, starting at ⌥⇧Space. If the user's
  dictation keys already include ⌥⇧Space, the assistant starts with no key ("Click to set")
  rather than a clash.
- `wakeWord` keeps its saved value. What changes is meaning: a woken request into a text
  field is now a question. Only people with the test switch (Savi, testers) have the wake
  word, so a line in the release notes is enough; no in-app notice.
- With the assistant off and `wakeWord` on, listening stops after the update (the orange
  dot goes away). That's the one visible change for someone who used wake-to-dictate.

### 7. Telling which mode started

Today both modes show the same voice bars and there are no sounds.

- **Pill (recommended):** the voice bars for a question are drawn in the assistant's own
  shape, not just a different color: the same bars with the small assistant dot at their
  left (a shape so it reads without color). Dictation is unchanged. No words.
- **Sound (recommended):** one soft tone when the wake word is heard, because the user is
  often not looking at the screen and there was no key press to feel. No sound for keys
  (a key press is its own confirmation), none at the end (ADR 0035 decided against it).
- VoiceOver users hear "Dictating" or "Asking" as an announcement at the start (silent when
  VoiceOver is off).

### 8. The other key mid-turn

| While… | Press the dictation key | Press the assistant key / say "Hey Jarvis" |
|---|---|---|
| Dictating (listening) | as today: hold/tap rules end it | **switches this take to a question** (recommended); the pill changes face. The wake word isn't heard while dictating (ADR 0020) |
| Asking (listening) | **switches this take to dictation** (recommended) | as today: ends it |
| The answer is coming or being spoken | stops the answer (as today); doesn't start dictating, so a press meant to stop can't paste | key: stops it (as today). "Hey Jarvis": stops it **and listens for the next question** (today it only stops) |

Switching a take is the fix ADR 0024 wanted from "answer that" / "paste it" (never built),
without words to remember: the route is decided at the end, so the press only changes the
start. The alternative is to ignore the other key while listening.

"Hey Jarvis" during an answer depends on the wake detector hearing the user over Morse's own
voice; with no echo cancelling (it would need voice processing on the mic), Morse saying
"Jarvis" could wake it. Worth a hand test; it can be gated to stopping only if it misfires.

### 9. Accessibility

- Both keys hold or tap, so neither needs a key held down; lone modifiers give a one-key
  option. Combinations work with Sticky Keys (macOS sends the latched modifier with the key).
- The recorder is a button: reachable by Tab and Space, with VoiceOver reading "Dictation
  key, ⌥Space".
- The mode cue is a shape plus a VoiceOver announcement, never color alone.
- **Hands-free dictation by voice goes away** with decision 2A. People who can't press any
  key today would use "Hey Jarvis, type …" (behind the test switch). macOS Voice Control
  covers dictating without keys; 2B keeps it in Morse. This is the main cost of the clean
  rule.

## Engineering

- **`Route`** loses the focus rule and "type": `decide(start:heard:)` with `.dictationKey →
  .dictate`, `.assistantKey` and `.wake → .ask` (dropping a leading "ask"). `editableFocused`
  goes from `Routing`; `FocusedField.isEditable()` is no longer read at the wake. Tests cover
  every start, "ask" stripping, and that no wording or focus turns a key dictation into a
  question.
- **The wake flow gets simpler.** Every woken turn is a question, so `prepareToAnswer()`
  (screen read and brain warm-up) starts at the wake rather than after `peek` transcribes
  the first second, which is up to ~1 s sooner and one fewer Parakeet run per turn.
  `isQuestion` and `peek` go. Smart Turn judges every woken turn. The "done" end word was
  for dictation: removed for woken turns, keeping the 2 s fallback and the key.
- **Keys per action** (`MorseKeys`): an `Action` (`dictate`, `ask`), a `KeyBindings` and a
  `Trigger` for each, and a pure `KeyConflicts` check (against the other action and a list of
  system shortcuts passed in). `KeyMonitor` reports `(Action, Trigger.Event)`, with
  KeyboardShortcuts names `dictate`, `dictateTap`, `ask`, `askTap`; the assistant's are
  registered only while a brain is picked. `asking` and the borrowed trigger go.
- **The system list** comes from Carbon's `CopySymbolicHotKeys` in the app (enabled entries
  only). No permission, no prompt.
- **Migration**: `askKeys` in defaults, set on first launch from the rules in §6.
- **The wake toggle** moves to the Assistant section of Keys; `useWakeWord` also requires
  `assistant.isOn`.
- **Files touched:** `Route.swift` and its tests, `Pipeline.swift` (routing), `MorseKeys`,
  `KeyMonitor.swift`, `AppModel+Keys/+Wake/+Assistant/+Dictation`, `KeysSettings.swift`,
  `AssistantSettingsView.swift` (one line), `SetupView.swift` (none, per §5), pill face and
  the wake tone (`PillMotion`/`PillView`). Not `Assistant.swift`, `PageShell.swift` or
  `OverlayPage.swift`.

## Recommendation

Make the wake word the assistant's, everywhere: "Hey Jarvis" always asks and listens only
while a brain is picked; dictation is only ever a key. Give the assistant a key the user can
change, next to dictation's, with clash checks against each other and macOS. Keep ⌥Space and
⌥⇧Space. Let the other key switch a take mid-way instead of spoken fix phrases. Mark a
question with a shape on the pill and a soft tone on wake.

## Calls for Savi

1. **Wake word with the assistant off:** listens only while a brain is picked *(recommended)*
   / listens and says "pick a model" / opt-in wake-to-dictate.
2. **"Hey Jarvis, type …":** drop it *(recommended)* / keep it as the one voice way to
   dictate (accessibility).
3. **Default keys:** keep ⌥Space and ⌥⇧Space *(recommended)* / something else.
4. **Tapped questions:** end when Smart Turn hears you're done, like a woken one
   *(recommended)* / end only on the second tap, as today.
5. **Cues:** a different pill shape for questions plus a soft tone on wake *(recommended)* /
   pill only / no change.
6. **The other key while listening:** switches the take *(recommended)* / is ignored.

Sources: [Wispr Flow Command Mode](https://docs.wisprflow.ai/articles/4816967992-how-to-use-command-mode),
[Wispr Flow hands-free](https://docs.wisprflow.ai/articles/6391241694-use-flow-hands-free),
[Superwhisper switching modes](https://superwhisper.com/docs/modes/switching-modes),
[Superwhisper shortcuts](https://superwhisper.com/docs/get-started/settings-shortcuts),
[ChatGPT macOS app FAQ](https://help.openai.com/en/articles/9703738-macos-app-faq),
[Apple: Dictate on Mac](https://support.apple.com/guide/mac-help/mh40584),
[Apple: Dictation keyboard shortcut](https://support.apple.com/en-am/guide/mac-help/aside/glose9f69f28/mac).
