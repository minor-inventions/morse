# The plan

*Claude, as CTO, 2026-11-23. Based on reading Clicky, OpenWhispr, Hermes Agent, Firecrawl and
mattpocock/skills line by line, plus research on the dictation and assistant market. Decisions
marked **needs Savi** wait for a yes.*

## Status, 2026-12-15

The rest of this file is the plan as written on 2026-11-23. This section says where it
stands; update it in the PR that changes it.

- **Swift and MIT:** decided (ADR 0001, 0002), so the two **needs Savi** marks below are
  settled.
- **Mac interface.** Dictation, Assistant, Dictionary and Settings share a glass window.
  Dictation and Assistant each have a shortcut editor and an on/off switch.
  Morse bundles Allo for its interface and dictations (ADRs 0074 and 0078).
- **Week 1, the Swift rebuild:** shipped (#2). A pre-push hook runs `just check` locally
  (`just setup`). GitHub Actions builds betas on request and runs `just check --unsigned` on
  every pull request, on its free `xcode-27` runner (ADR 0059, 0068, 0073).
- **Week 2, talk to AI tools:** shipped. Morse knows the front app and sorts it into terminal,
  code editor, AI chat or prose (#43). It learns a project's names when Claude Code runs in
  the terminal in front (#24), when a shell prompt there sits in a git repository (ADR
  0019), from the Claude app's Code sessions (ADR 0022), or from the file or workspace a code
  editor's front window shows (ADR 0045). Word list and fixes (#20, #21, #22),
  optional cleanup with a provider picker (#20, #52, #55), speech model picker (#15), evals
  (#14). Code words heard right but written as English ("app model dot swift") get written
  the way they're spelled in code places, using the code names near the cursor too (ADR 0017).
  Code words the model misheard ("app modal dot switch") are matched to a real name in the
  project or on screen when one is close (ADR 0019, #92), also when a fast "dot swift"
  blurs into "docs work" (ADR 0022). A second speech model, Cohere Nano on MLX, can be picked
  in Settings for fast speech and code words; Parakeet stays the default (ADR 0030).
- **Week 3, ten people:** signed, notarized downloads that update themselves are out (#54,
  #56; 0.3.0 and 0.3.1 on saviii/morse-releases). Not in this repo: a landing page, and
  whether ten testers have it. The assistant release hold stays in place. See
  `SCOPE.md` for the limited development exception.
- **Week 4, launch:** started. The repo went public on 2026-12-15 (ADR 0073); the demo video and posts are still to do.
- **From the Hex comparison:** pasted text is marked transient for clipboard managers, ⌘V is
  pressed by character so Dvorak works, and `just check` flags new network calls without an ADR.
  The local dictation trial checks the starting process before paste, recovers partial
  text after missing audio and checks code tokens as well as numbers and negations
  during cleanup. History has app filters and a local brief preview. Assistant shows
  past questions and answers. Dictionary holds custom spellings and spoken fixes.
  [Pause transcription, a spoken stop and overlapping takes](development.md#local-dictation-trials)
  are off by default. Continuation spacing is test-only.
- **Wake word:** decided (ADR 0018) and built in the app behind a test switch, off by
  default (ADR 0020, `MorseWake`), on LiveKit's stock "hey Jarvis" model until "hey Morse" is
  trained with Savi's LiveKit account. Ships to testers only after his voice test passes.
- **Stage 2, show me, v1 (speak):** built, off until a brain is picked in Settings →
  Assistant (ADR 0023–0027). ⌥⇧Space (changeable) or the wake phrase asks about the front
  window (the wake phrase only asks, ADR 0037); the answer streams from OpenAI, Anthropic or a server on this Mac and is spoken by
  Kokoro or Phonon on this Mac (Apple's voice until it downloads, ADR 0034), or by Fish Audio with the user's own key (ADR
  0033, Kokoro takes over if it fails). Not yet: lowering other apps' sound while Morse talks
  on speakers (it happens only under Apple's canceller, ADR 0044).
- **Assistant model selection** (proposed ADR 0052) keeps a connection and model ID
  together. In the main window, Settings lists models by task and previews a provider’s
  recommended defaults. Local offers Apple Intelligence for cleanup and downloadable
  Qwen3 for cleanup and spoken questions. Locally built copies can use a ChatGPT plan for
  cleanup and answers during the private beta (ADRs 0074 and 0077). Ask also works
  with installed Antigravity and Claude Code agents for spoken questions and answers
  without the screen or actions (proposed ADRs 0053 and 0054). Codex streams screen-aware answers through the
  installed CLI’s ChatGPT login (proposed ADR 0058). The assistant release hold still applies.
- **Stage 2, show me, v2 (point):** built. While Morse answers it points, rings, highlights,
  underlines or labels the things it's talking about in the window it read, each mark drawn
  as its sentence starts and normally gone 3 s after speaking ends (ADR 0028, `MorseOverlay`).
  The model names what it means ("the Export button") and Morse finds it itself, in the
  Accessibility list and then in text read off the window's picture, drawing nothing when
  unsure (ADR 0032, `MorseLocator`; numbers in `docs/research/assistant-locator.md`).
- **Stage 2, guided explanations and coding review:** implemented for review. Morse
  uses the user's selection, circle or pointer, can keep a source mark beside a
  diagram and lets the user revisit its steps. A walkthrough checks one requested
  step at a time. The user can separately review a Claude Code or Codex brief, save notes,
  approve a one-file edit, undo it and compare local test runs. `just checkout-demo`
  exercises the regression case offline (proposed ADRs 0055–0057).
- **Stage 2, conversations:** built. Questions one after another share the last six
  exchanges in memory; with the wake word on, the mic listens 8 s after each answer for a
  follow-up, and a closer, a new app or the window passing ends it; the key or the wake word
  over an answer stops it and listens; the board and page stay up while it lasts (ADR 0040,
  `Conversation`, `FollowUp`, `Closers`), with Apple's echo canceller for the length of a
  conversation and voice barge-in (`Duplex`, `BargeIn`): with headphones, and on speakers
  while the canceller runs, dipping first (Savi, 2026-12-09).
- **Stage 2, show me, v3 (draw):** built. Beyond marks, Morse draws a picture of its own in a
  glass panel sized to fit, light or dark with the system (ADR 0036, 0041): a board for a
  brain on this Mac, and for a cloud brain a canvas page it writes in HTML and SVG, by
  default whenever a picture helps (ADR 0039), drawing the thing itself in a semantic palette
  (ADR 0042, decision 1; generated illustrations wait).
- **Capability registry:** built. What the brain can do is one module each behind
  `Capability` (`MorseAgent/Capabilities/`): marks, the board and the canvas show by tags in
  the answer, and actions are tool calls (ADR 0038).
- **First actions in Ask:** built, off. A cloud brain can open an app, set a timer or search the
  web (Exa with the user's own key, else the browser), only once it passes the must-not-act
  evals (`just must-not-act`, ADR 0043). No model has passed yet, so it's behind a hidden
  switch (`assistantActions`).
- **Stage 3, Control Mac** is implemented for review. Tap ⌃⇧Space to type or hold
  it to speak. Routine steps start immediately. The pointer companion follows
  the task until Control closes. Morse checks the result before continuing and
  asks about uncertain steps. Local commands work without an account. Control
  needs Cua Driver for input and Accessibility to check targets. Window pictures,
  model suggestions and sharing a picture each need a user choice (proposed
  ADRs 0069 and 0071).
  Dictation and Ask have no access to this session.
- **Echo cancelling on speakers:** built. In a conversation on speakers, LocalVQE (a 5.3 MB
  model run on this Mac, downloaded the first time) takes Morse's own voice out of the mic
  in place of Apple's canceller; headphones keep Apple's (ADR 0044, `CancelledMic`).
- **Assistant speed:** a woken question goes to a cloud brain in the pause where Smart Turn
  heard it finished, about 0.3 s before the turn ends, and is dropped if the user talks on.
  On by default since 2026-12-10 (ADR 0035, decision 6; `assistantEarlyQuestions` turns it
  off). Each answer's step timings, never words, are kept on the Mac while history is, for
  `just turn-times` (ADR 0046).
- **In progress on other branches:** skipping cleanup when there's nothing to clean (ADR
  0009, step 2), and research on speech providers and local models.
- **Not built from "How Morse is built" and "Repo layout":** `registry/models.json` (models
  are Swift data for now: `SpeechModel` and `CleanupProvider.all`), per-package `AGENTS.md`
  files (there's one `MorseKit` package with a target per area), `skills/`, issue forms, and
  the `MorseServer` target.

## What the research says

**The market.** Dictation is crowded and well funded. Wispr Flow raised $280M at a $2B
valuation in August and has its own speech model. Raycast shipped "Dictate to AI" with
focused-app context on November 4, which is close to our stage 1. Handy (MIT) is the most
starred open-source dictation app and is deliberately minimal. OpenWhispr (MIT, 12k stars) is
the most complete open-source one and has sprawled into meetings, teams and enterprise.

**Assistants that see the screen.** Clicky went viral in April with 8k stars and became a YC
company. The launch post (3M views, 15.7k likes) pitched it as a teacher: Farza used it to
learn DaVinci Resolve, with the cursor pointing at what to click. That's the lesson for stage
2: the first job for "show me" is learning a hard app, not general chat. The top complaints in its issues: it can't act ("if
it can't type on my behalf what's the USP?"), it's cloud-only, you can't bring your own keys,
and it has no memory. Its open-source repo is now frozen. OpenAI bought Sky for Mac control
and shut its Atlas browser down after under a year. Computer-use models score about 85% on
short benchmark tasks and about 20% on long ones, so letting an agent click around your Mac
unsupervised is still unreliable.

**The open gap.** Nobody has a fast, open, bring-your-own-model voice layer for the Mac that
goes from dictation to "show me" to "do it", and that other agents can use as their voice and
eyes. Clicky proved people want the experience. Its weaknesses are the openings.

**What to copy.**

- From Clicky: the pointing trick. The model writes `[POINT:x,y:label]` at the end of its
  answer, and the app flies a cursor there. No tool-calling needed. Also its rules for
  answers that are meant to be heard: short, no markdown, no "want me to…?" endings.
- From OpenWhispr: models listed as data (a JSON catalog with what each model can do), a
  separate model choice per job, reading the front app through Accessibility without screen
  recording, learning dictionary words from your corrections, and its paste method (wait
  until the app has read the clipboard before restoring it; type instead of ⌘V in Chrome).
- From Hermes Agent: a plain agent loop with a budget and voice interruption, tools as a
  small registry, skills as `SKILL.md` folders the agent can write for itself, memory kept
  tiny with everything else searchable, and a fixed system prompt per session so caching
  keeps it fast and cheap.
- From Firecrawl and mattpocock/skills: one `AGENTS.md` as the source of truth, short, with
  folder-level ones where needed; a list of rejected ideas so agents stop re-proposing them;
  issues written so an agent can execute them; workflow skills (below).

**What to avoid.** OpenWhispr's top complaint is Whisper inventing text during silence. We
already fixed that. Its 1,153-line `CLAUDE.md` tracks issue numbers and won't scale. Hermes has
54,000 open issues and PRs and 25 chat-app integrations; we stay small.

## Stack: switch to native Swift now (needs Savi)

The first version is Tauri and Rust. I recommend rewriting it in Swift this week, while it's
400 lines.

- The fastest local speech model on a Mac is Parakeet running on the Neural Engine through
  FluidAudio, about 0.2s per sentence against about 1s for Whisper. FluidAudio is Swift
  (Apache-2.0). So is WhisperKit (MIT), and so is Apple's own built-in speech model.
- Stage 2 is overlays: a cursor that flies across every screen, panels that float without
  stealing focus. That's AppKit. Clicky, VoiceInk and Ghostty all do it natively.
- Screen capture, Accessibility, Shortcuts and App Intents are all Swift-first APIs.
- From Rust, each of these needs a bridge. OpenWhispr shows where that goes: Electron plus a
  dozen Swift helper programs.
- What we give up: an easy Windows version later, and a day of work. Windows isn't a goal.

The agent part needs no big framework. It's a loop, HTTP calls to model APIs, and files.
There's an official MCP SDK for Swift.

## How Morse is built

Every thinking part is a slot behind one small interface, picked by the user per job.

| Slot | Local (no key) | Cloud options (user's own key) |
|---|---|---|
| Speech to text | Parakeet (FluidAudio), Cohere Nano (MLX), Whisper (WhisperKit), Apple | Deepgram, AssemblyAI, OpenAI, ElevenLabs, Groq |
| Language model, per job: cleanup, answers, agent | Apple Intelligence, downloaded Qwen3 or a local server | Anthropic, OpenAI, Gemini, OpenRouter, anything OpenAI-compatible |
| Text to speech | Kokoro, Phonon, Apple voices | ElevenLabs, Cartesia, OpenAI |
| Vision / computer use | Same as the language model | Same |

- **Models are data.** `registry/models.json` lists every model and what it can do (vision,
  tools, streaming). Adding a new model is a JSON change. A retired model points to its
  replacement.
- **Keys** live in the macOS Keychain.
- **Context** is gathered only on keypress: the front app and window, selected text, the
  focused text field, the project folder if it's a code editor, and a screenshot only if the
  job needs one. The status window shows exactly what was sent.
- **The agent** is a loop with tools, skills and memory, modeled on Hermes. Tools come from
  MCP servers, Shortcuts and a few built-ins. Anything irreversible asks first.
- **Morse as an MCP server** (stage 2): other agents can call `listen`, `see_screen`,
  `speak`, `point`, `show`.
- **Evals** decide model upgrades. `evals/` holds recorded audio with the expected text,
  prompts with expected results, and latency targets. A new model goes in if it wins.

## Repo layout

```
AGENTS.md                 the one instruction file for agents (CLAUDE.md links to it)
VISION.md  README.md  LICENSE  CONTRIBUTING.md  SECURITY.md
SCOPE.md                  what's in and out; .out-of-scope/ holds rejected ideas
justfile                  just check · just test · just run · just release
project.yml               XcodeGen: generates the Xcode project, so nobody edits .pbxproj
App/                      the thin Mac app: menu bar, windows, permissions, settings
Packages/                 Swift packages, each with its own tests and AGENTS.md
  MorseCore               shared types, settings, events
  MorseAudio              mic, voice activity detection
  MorseSpeech             speech engines, model downloads and local MLX inference
  MorseContext            front app, selection, focused field, screenshots
  MorseInsert             paste and typing
  MorseModels             model registry, LLM providers, Keychain
  MorseAgent              loop, tools, skills, memory, MCP client
  MorseVoice              text-to-speech providers
  MorseOverlay            pointing cursor, panels, canvas
  MorseServer             Morse as an MCP server
registry/models.json      the model catalog
skills/                   skills that ship with Morse (SKILL.md format)
evals/                    audio, prompts and latency targets
docs/                     architecture, privacy, decisions (docs/adr/)
.agents/skills/           our development skills (.claude/skills links here)
.github/                  CI, issue forms with a "done when" field
```

## How we work

You talk, agents build, you judge. The loop for any feature:

1. You describe it, by voice if you like.
2. **grill-me** asks you questions until nothing is ambiguous.
3. **to-spec** writes it up as a GitHub issue with a clear "done when".
4. **to-tickets** splits it into slices small enough for one agent session each, labeled
   `ready-for-agent`.
5. Agents build each slice in its own worktree with **tdd**, then **code-review** checks it
   against the spec and our standards.
6. **pr** opens it with screenshots or a screen recording and a one-line risk call, written
   for you, not for engineers. You approve; it merges.
7. **retro** after a session turns repeated mistakes into checks, so they can't happen again.

Also: **diagnosing-bugs** (reproduce first, then fix), **run-morse** (build, launch, screenshot),
**release** (sign, notarize, publish; you hold the keys), **handoff** (pass work between
sessions). Most of these come from mattpocock/skills (MIT) and get adapted to Morse.

Guardrails: a Claude Code hook blocks force-push and other destructive git commands, and
`just check` must pass before every push: a pre-push hook runs it (`just setup`; unsigned
without Savi's signing identity, ADR 0079).

## License: MIT (needs Savi)

MIT, like Handy, OpenWhispr, Clicky and Hermes. It gets the most people using and
contributing, which serves both goals. Firecrawl's AGPL protects a hosted business from
copycats; we don't have one, and if we ever do, it can live in a separate repo.

## The next four weeks

1. **Week 1: the Swift rebuild.** New layout, `AGENTS.md`, dev skills, CI. Parakeet for speech.
   Same experience as today, faster. Signed with your Apple account so permissions stick.
2. **Week 2: talk to AI tools.** Knows the front app. In a code editor, reads the project's
   file and function names and writes `useEffect`, not "use effect". Optional cleanup by a
   language model. Model picker. Evals for accuracy and speed.
3. **Week 3: ten people.** Signed download, auto-update, a landing page. Hand it to ten
   people who live in Claude Code or Cursor and watch them use it.
4. **Week 4: launch.** A 30-second demo video, the repo goes public, posts on X, Show HN and
   r/LocalLLaMA. Then "Show me" starts.

## Risks, honestly

- **Raycast, Wispr and OpenAI will make basic dictation and screen questions free.** We don't
  win on transcription. We win on being open, letting you pick models, working well for
  developers, speed, and taste.
- **Agents that act are still unreliable on long tasks.** Stage 3 starts with actions through
  apps' own connections and asks before anything irreversible.
- **macOS permissions are scary and fragile.** Ask for each one only when it's first needed,
  explain why in one line, and sign every build so macOS remembers the grant.
- **Scope.** The vision is big and there's one of you. Each stage ships before the next
  starts, and `SCOPE.md` says no to everything else.
