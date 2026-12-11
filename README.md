# Morse

Dictation for talking to AI tools on a Mac. Hold ⌥Space, say what you want, let go, and the
text is pasted into the app in front: Claude Code, Cursor, ChatGPT, a terminal. Speech is
turned into text on your Mac. Open source, MIT.

It's early. Where it's headed: [VISION.md](VISION.md).

## Use it

[Download Morse.dmg](https://github.com/saviii/morse-releases/releases/latest/download/Morse.dmg),
open it and drag Morse to Applications. You need macOS 15 or later on Apple Silicon.

With Homebrew, run `brew install --cask sreejithraman/tap/morse`.

Morse lives in the menu bar as a dot and a dash. The dash waves while it listens, breaks into
three dots while it works, and turns into `!` when something's wrong. A pill at the bottom of
the screen shows the same, so you can see it in full-screen apps too. On first launch Morse
downloads its speech model (Parakeet Clean, about 440 MB) and walks you through setup.
Settings → Speech model also offers Cohere Nano, which keeps up better when you talk fast
and mishears fewer code words. It downloads (about 570 MB) only if you pick it, and runs on
this Mac like Parakeet. Parakeet Ultra is there too, on trial: English with the same files as
Parakeet Multilingual (about 630 MB), and Morse's rules for how it writes numbers.

**The key.** Hold ⌥Space and talk; let go and the text lands. Or tap it, talk hands-free, and
tap again to finish. In Settings → Keys you can pick another key, including a modifier on its
own like Right ⌥ or 🌐 Fn, or use separate keys for hold and tap. Your last
dictation stays on the clipboard, so ⌘V pastes it again if it went to the wrong window.

**Permissions.** Setup asks for two. Microphone, so Morse can hear you. Accessibility, so it can press
⌘V in the app you're in; without it Morse copies the text and you paste it yourself. A
modifier on its own as the key also needs Accessibility.

**Your words.** Morse knows about 200 common developer words and writes "use effect" as
`useEffect`. When the terminal in front is in a project (Claude Code is working there,
or the prompt sits in a git repository), a code editor's window shows a file or workspace in
a git repository (Cursor, VS Code and Xcode; other editors when their window names the file), or the Claude app is in front with Code
sessions open, it also learns that project's file and function names (in the Claude app, the two
projects whose sessions worked most recently), and in code apps the code names on screen
near the cursor. When the speech model nearly hears one of those names ("app modal dot
switch", or "app model docs work" said fast), Morse writes the real name
(`AppModel.swift`). The names are kept in memory only, never saved or sent anywhere. Add your own in Settings → Words, or in
`~/Library/Application Support/Morse/words.txt`, one per line, how you say it and how it's
written:

```
app model dot swift -> AppModel.swift
fluid audio -> FluidAudio
```

Got a word wrong? Click it in the menu bar popover to fix it for next time. Fixes like
`localhost:3000`, `--release` or `API_KEY` only happen in terminals, code editors and AI chat
apps; in Notes or Mail, what you said stays as you said it. In those code apps Morse also
writes code you didn't list: "open app model dot swift" pastes `AppModel.swift`, "the speech
to text protocol" `SpeechToText`, "recorder dot stop" `recorder.stop`. It reads the text
around the cursor there, takes out the code names it can see (`FluidAudio`,
`Transcript.clean`) and spells those the same way. That text never leaves your Mac and is
dropped once the names are out ([ADR 0017](docs/adr/0017-code-words-get-written-the-way-they-re-spelled-b.md)).

**Cleanup (optional, off by default).** Settings → Cleanup → "Clean up what I say" sends the
text of each dictation to a language model you pick, with your own key, to fix grammar and
cut repeats: Anthropic, OpenAI, OpenRouter, Google Gemini, Groq, Ollama or LM Studio on your
Mac, or any server that speaks OpenAI's API. If the model is slow, Morse pastes your text
without it. It also pastes your text as heard if the model changed a number or dropped or
added a "not" ([ADR 0005](docs/adr/0005-text-stages.md)).

**Ask about the screen (optional, off by default).** Settings → Assistant picks a brain:
OpenAI or Anthropic with the same key cleanup uses, or a server on your Mac that speaks
OpenAI's API (such as `mlx_vlm.server` running Qwen3-VL-4B). Then press ⌥⇧Space and ask, or
say the wake phrase ("Hey Jarvis, what's on my screen?"). The wake phrase only ever asks, and
listens only while a brain is picked; ⌥Space only ever dictates. Both keys can be changed in
Settings → Keys ([ADR 0037](docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md)). Morse reads the text of the window in front, sends it with your
question, and speaks the answer as it streams in. While it talks, it can point at what it's
talking about: a ring, an arrow, a highlight or a short note drawn over the real window, each
appearing as the sentence about it starts and gone 3 seconds after Morse stops. The model
names what it's pointing at ("the Export button", "Permission denied") and Morse finds it
itself, in what Accessibility lists and in text it reads off the picture on your Mac; if
it can't be sure, it draws nothing. The marks never take a click or a key, and they're
never drawn near a password field
([ADR 0028](docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md),
[0032](docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md)). ⌥⇧Space or the wake word stops
it and listens for your next question; Esc stops it and ends the conversation.
Questions asked one after another are a conversation: Morse remembers the last six questions
and what you heard of its answers, in memory only, until the conversation ends. With the wake
word on, the mic stays open for 8 seconds after each answer (the pill keeps its shape, with
the voice bars dimmed), so you can follow up without the phrase; "thanks", "that's all" or
"never mind" ends it with no reply, and so does switching to another app or waiting. With the
wake word off, press ⌥⇧Space within those 8 seconds to follow up. A board or page stays up
while the conversation lasts, and a follow-up can add to it. During a conversation Morse
takes its own voice out of what the mic hears, so the wake phrase is heard over it. With
headphones that's Apple's echo canceller (the same mic, no new permission; it also lowers
other apps' sound while Morse talks). On speakers it's LocalVQE, a 5.3 MB model run on your
Mac, downloaded the first time a conversation runs on speakers (Apple's canceller stands in
until then), and other apps' sound stays as it is
([ADR 0044](docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md)). You can also just talk
over an answer: Morse lowers its voice, and if what you said is more than "mm-hmm" it stops
and takes it as your next question ("stop" or "never mind" stop it and wait). If it was
nothing, its voice comes back up after a moment. On speakers this works only while the echo
canceller runs, and Morse ignores its own words heard back
([ADR 0040](docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md)). The voice is Kokoro, run on your Mac (about 95 MB, downloaded once), with Apple's voice
until it's ready. Under Voice → Model you can pick Phonon instead (about 170 MB, also on your
Mac), which starts speaking sooner. Or pick Fish Audio under Voice and paste your own Fish Audio key: each
sentence of the answer goes to Fish Audio as text to be spoken, in its default voice, one
of yours, or any voice ID from its library. If Fish Audio fails (a bad key, no network, out
of credit), your Mac's voice says so in one line and finishes the answer
([ADR 0033](docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md)). "Also send a picture of the window" adds a screenshot to each question (768 pixels on
its longest side, for a quicker answer; the full-size one is used only on your Mac, to find
things it points at); it's off
by default and asks for Screen Recording only when you turn it on. With a password field or
password manager in front, Morse reads and sends nothing. Questions and answers show in Home
like dictations; what was on screen is never kept
([ADR 0023](docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md)–[0027](docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md)).
A woken question doesn't wait out the 2-second pause dictation uses: a small model on your Mac
(Pipecat's Smart Turn, 8.7 MB, in the app) listens to how you finished, and if it heard a
finished question, Morse answers after half a second of quiet. A question that trails off
("and um…") still gets the full 2 seconds. Once Morse hears "ask", it reads the screen and
opens the connection to your cloud brain while you're still talking, and it starts speaking
at the answer's first comma. The question itself goes to the brain in the pause where it was
heard finished, about 0.3 s before the turn ends; if you keep talking, that request is
cancelled and its answer thrown away, which costs a fraction of a cent on your account
([ADR 0035](docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md)).

**Actions (off for now).** A cloud brain can also open an app, set a timer or search the
web when you plainly ask it to. Search uses Exa with your own key (Settings → Assistant →
Web search) and the brain answers from the results; with no key, your browser opens the
search. It acts only once it passes Morse's evals of
requests where it must not act (`just must-not-act`,
[ADR 0043](docs/adr/0043-the-assistant-s-first-actions-open-an-app-set-a.md)). No brain has
passed yet, so actions are off unless you turn on the hidden switch
(`defaults write <bundle id> assistantActions -bool YES`). Morse never sends, buys, deletes
or types into another app on its own.

**Privacy.** What you say stays on your Mac. The only things that leave are the ones you turn
on: the cleanup call, the assistant's questions, a cloud voice, and web searches. Morse listens only while you hold the key or have tapped it on, and your
voice is never kept. The wake word is the exception. It's still in testing: its setting
shows only after `defaults write fyi.savi.morse wakeWordTesting -bool YES` and a relaunch,
it's off until you turn it on, and it listens only while a brain is picked. While it's on,
the mic stays open and macOS shows its orange dot the whole time, and until you say the
phrase Morse holds only the last 3 seconds, in memory, overwritten as it goes
([ADR 0020](docs/adr/0020-wake-word-in-the-app.md)). A woken question starts from 1.5
seconds back so the phrase is caught whole; the phrase and anything before it are cut from
the question, unless the phrase was misheard
([ADR 0037](docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md)). Home lists what you said in the last 7 days (up to 500 dictations), in
a file on this Mac; switch it off or clear it there. While it's on, the assistant's timings
(how long each step of an answer took, never the words) are kept beside it for `just
turn-times`, and go when you clear it ([ADR 0046](docs/adr/0046-the-assistant-s-turn-timings-are-kept-on-the-mac.md)). Nothing typed into a password field is
kept, and what you said never goes into logs ([ADR 0013](docs/adr/0013-local-history.md)).
In terminals, code editors and AI chat apps Morse reads the text around your cursor when you
press the key, for code names; never in a password field, and nothing of it is kept. In a
code editor it also reads which file or workspace the front window shows, to find the project
([ADR 0045](docs/adr/0045-code-editors-give-the-project-of-the-file-their.md)).
What it pastes stays on the clipboard, so ⌘V pastes it again, marked so clipboard managers
like Raycast, Maccy and Paste don't keep it, and never sent to your other devices through
Universal Clipboard. A dictation into a password field doesn't stay: your clipboard from
before goes back.

It goes online for these, and nothing else:
- Downloading models: the speech models, the voices (Kokoro, Phonon) and the echo canceller
  for speakers (LocalVQE), each from a fixed version on Hugging Face, checked against hashes
  built into Morse ([ADR 0014](docs/adr/0014-pinned-model-downloads.md)).
- Cleanup, if you turn it on: text only, to the provider you picked.
- The assistant, if you pick a cloud brain: your question and the window's text, plus the
  picture if you allowed it, to that provider; in a conversation, also its earlier questions
  and answers as text, never earlier screens.
- The answer's text to Fish Audio, if you picked it as the voice.
- A web search to Exa, only with actions switched on (the hidden switch above) and your Exa
  key: just the query the brain wrote, never the screen, your voice or the conversation.
- A daily update check.

No account, no subscription. The decisions behind each network call are in
[docs/adr](docs/adr/).

**Something not working?** [docs/troubleshooting.md](docs/troubleshooting.md) covers permissions,
the microphone, and text that didn't paste.

**Updates.** Morse checks for a new version about once a day and asks before installing it.
"Check for Updates…" in the menu bar popover checks now. What a check sends:
[ADR 0010](docs/adr/0010-update-checks.md).

## Build it

You need macOS 15 or later on Apple Silicon, Xcode 26 or later, and:

```bash
brew install xcodegen just
```

```bash
xcodebuild -downloadComponent MetalToolchain
```

The second is Apple's Metal compiler (about 840 MB), which builds the GPU code Cohere Nano
runs on (MLX).

```bash
just setup
just run
```

`just setup` turns on a git hook that runs the signed `just check` before every push.
For a local check without an Apple Development identity, run `just check --unsigned`.
It runs the full checks, including unit tests and a Debug app build, with signing off for
that build. GitHub Actions runs the same unsigned check on Apple Silicon for pull requests
to `main` and reuses package downloads on later runs of the same pull request.

`just run` generates `Morse.xcodeproj` from `project.yml`, builds a signed Debug app and
launches it. The project defaults to Savi's Apple Development team (`7V37E9XS66`). To run
your own build, set `DEVELOPMENT_TEAM` in `project.yml` to your team and use a matching
Apple Development identity. Use the same identity across builds to keep macOS Microphone
and Accessibility grants. Debug builds transcribe 2–4× slower, so for daily use run
`just install`, which puts a Release build in /Applications.

| Command | What it does |
|---|---|
| `just` | Lists every recipe |
| `just setup` | Once per clone: every `git push` runs `just check` first and stops if it fails |
| `just check` | Format check, no audio files in git, no new network call without an ADR, the architecture rules (`just guards`), unit tests, signed app build, no compiler warnings. Add `--unsigned` for a local compile-only app build |
| `just test` | Unit tests for `Packages/MorseKit` |
| `just run` / `just install` | Debug build and launch / Release build into /Applications. One at a time per Mac: a second one waits |
| `just eval` | Spoken test prompts through the real pipeline: code words right, word accuracy, speed. `--model cohere-nano` for the other engine |
| `just scoreboard` | Speed and accuracy for the next release, checked against budgets. History in `docs/quality/scoreboard.md` |
| `just must-not-act` | The assistant's evals for acting: requests where it must not open, time or search anything. A brain may act only with none (ADR 0043) |
| `just speech-bench` | Compares speech engines (Parakeet, other local models, Deepgram) on the eval clips. `--cloud` measures the cloud speech providers and voices with your own keys, after showing the cost. Research only |
| `just test-e2e` | `say` speaks a prompt and Parakeet and Cohere Nano transcribe it; also checks Cohere Nano's memory and speed |
| `just live-test` | Drives the real app with recordings in place of the mic, into TextEdit or `--app <name>`. Takes over the keyboard. App results: [docs/qa/compat-matrix.md](docs/qa/compat-matrix.md) |
| `just logs` | Streams the app's logs |
| `just turn-times` | Where your last 20 assistant waits went, step by step: waiting to be sure you'd finished, the brain's first words, the voice. Timings only, kept on your Mac |
| `just format` | Fixes formatting |
| `just release <version>` | Signed, notarized DMG and update feed. Needs the maintainer's keys |

The full list, with flags, is in [AGENTS.md](AGENTS.md).

### How a dictation works

```
key down  → record (16 kHz mono, MorseAudio)
key up    → too quiet? stop here: silence never reaches a model
          → Parakeet on the Neural Engine, listening for your words (MorseSpeech, FluidAudio),
            or Cohere Nano on the GPU if you picked it (MorseSpeech, MLX), its numbers
            written back the way you said them ("2 minutes" → "two minutes")
          → spelling: starter words, project names, your words, your fixes
          → text rules like localhost:3000 (terminals, editors, AI chats only)
          → cleanup by your model, if it's on
          → paste with ⌘V; the text stays on the clipboard (MorseInsert)
```

`MorsePipeline` runs everything from the audio to the text, and both the app and `just eval`
use it. Without cleanup, text lands about 230–265 ms after the key comes up
([ADR 0009](docs/adr/0009-fast-cleanup.md)). The text stages are explained in
[ADR 0005](docs/adr/0005-text-stages.md), and how speed is measured in
[ADR 0006](docs/adr/0006-latency-trace.md).

### Where things live

- `App/`: the thin Mac app (menu bar, pill, Settings, hotkey). `App/AppModel/` is the
  app's state, one file per concern: keys, dictation, paste, history, setup, problems,
  the pill.
- `Packages/MorseKit/`: all the logic, split into targets that test without the app.
  [AGENTS.md](AGENTS.md) says what each one does.
- `evals/`: test sets for `just eval`.
- `scripts/`: the release script, the live test, the drawing of the mark, and the
  checks (network guard, file-size limits).
- `docs/`: the plan, decisions and research. Start at [docs/README.md](docs/README.md).

### Tests and evals

`just test` runs the unit tests in a few seconds and needs no permissions. While working on
one area, run one suite: `just test --filter <Name>`.

`just eval` scores dictation on 30 synthetic prompts (spoken by `say`) and downloads the
speech model once. `--set evals/holdout.json` uses prompts no word list was written against,
and `--set evals/prose.json` checks that everyday sentences come through unchanged.
`--no-code-words` skips the code-words stage, and `--nearby <file>` uses a file's code names
as if they were on screen.
`just record-evals` records your own voice in one sitting of about 15 minutes: the 30
dictation prompts (`just eval --mine`), 40 questions for the assistant (for tuning when it
decides you've finished, `research/turn-taking`) and 10 messy dictations
(`just eval --mine messy`). The clips stay in Application Support and never go in the repo.

### Releases

`just release <version>` builds a signed, notarized DMG and an update feed and uploads
nothing. Downloads and the feed are published to
[saviii/morse-releases](https://github.com/saviii/morse-releases). The signing keys live in a
keychain of their own that stays locked except during a release, so it asks for that
keychain's password once (`scripts/release-keychain.sh`, ADR 0015). Steps and one-time setup:
[docs/RELEASING.md](docs/RELEASING.md).

### Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md), then [AGENTS.md](AGENTS.md) for the rules and
[SCOPE.md](SCOPE.md) for what's being built now.

## License

MIT. See [LICENSE](LICENSE).
