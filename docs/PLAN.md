# The plan

*Claude, as CTO, 2026-11-23. Based on reading Clicky, OpenWhispr, Hermes Agent, Firecrawl and
mattpocock/skills line by line, plus research on the dictation and assistant market. The
decisions marked **needs Savi** are settled.*

## Computer use, 2026-12-27

The goal is fewer turns from a typed or spoken request to the right result.
Follow the [work tracker](computer-use.md) and the
[research plan for phases 7–12](research/computer-use.md). First reproduce
the typed benchmark, then check actual tab selection before adding shortcuts.
Keep voice regression results separate. The assistant release hold remains. Follow
[ADR 92](adr/0092-apps-are-driven-through-their-own-interfaces-bef.md).
[Skyfall](https://github.com/PycKamil/skyfall) suggests handling more commands
locally. [Pomerado](https://github.com/Pomerado/pomerado) shows how one tested
operation can serve many requests with different inputs.

1. **Common commands.** Cover explicit menu paths, browser navigation and
   corrections between two simple app opens. Test the full request with and
   without a planner. Count planner calls and actions. A correction should
   open only the final app. A menu item must be unique, enabled and in the
   front app. Stop on changed focus or uncertain delivery.
2. **Repeated work.** Start with read-only searches on sites the user names.
   Keep destinations in reviewed code and encode the query as data. Check the
   resulting host and query, including punctuation and non-English text.
   Report that the search opened, without claiming to have read results.
3. **Verify the gain.** Replay the same requests on main and the candidate on
   the same Mac. Include a missing item, a duplicate, a mid-command stop, a
   sign-in page and a compound request. Separate cold from warm runs. Record
   median and p95 key release to first action and to verified outcome, planner
   calls, wrong actions and false success reports. Keep fixtures synthetic.
   A faster first action alone cannot establish a win.
4. **Expand only on evidence.** Pick the next repeated task from failures in
   that suite. Test a local recipe with typed inputs, explicit destinations and
   a check for success. Before saving any user-defined recipe, require review,
   a way to remove it and tests for stale targets. Never store credentials or
   replay an uncertain write. Leave generated scripts and background learning
   out of this rollout.

## Status, 2026-12-15

The rest of this file is the plan as written on 2026-11-23. This section says where it
stands; update it in the PR that changes it.

- **Swift and MIT:** decided, so the two **needs Savi** marks below are
  settled.
- **Mac interface.** Dictation, Assistant, Dictionary, Insights and Settings share a glass window.
  Dictation and Assistant share a shortcut editor and on/off switch. Assistant has
  Mac commands without a provider, model setup, thinking effort for supported models and Open Chat. Conversations
  stay in the floating chat. Diagrams, illustrations and interactive answers appear inline and can expand or float
  independently. Single spoken requests route after transcription before any screen capture.
  Morse bundles Allo for its interface and dictations.
- **Week 1, the Swift rebuild:** shipped (#2). GitHub Actions ships a beta after each merge that changes
  the app and runs `just check --unsigned` on every pull request, as three
  parallel jobs on its free `xcode-27` runner.
- **Week 2, talk to AI tools:** shipped. Morse knows the front app and sorts it into terminal,
  code editor, AI chat or prose (#43). It learns a project's names when Claude Code runs in
  the terminal in front (#24), when a shell prompt there sits in a git repository, from the Claude app's Code sessions, or from the file or workspace a code
  editor's front window shows. Word list and fixes (#20, #21, #22),
  optional cleanup with a provider picker (#20, #52, #55), speech model picker (#15), evals
  (#14). Code words heard right but written as English ("app model dot swift") get written
  the way they're spelled in code places, using the code names near the cursor too.
  Code words the model misheard ("app modal dot switch") are matched to a real name in the
  project or on screen when one is close (#92), also when a fast "dot swift"
  blurs into "docs work". Cohere Nano on MLX can be picked
  in Settings for fast speech and code words. TinyASR offers a smaller English download.
  Parakeet Unified, on the graphics chip through transcribe.cpp, is the default, as on Omarchy.
- **Week 3, ten people:** signed, notarized downloads that update themselves are out (#54,
  #56; 0.3.0 and 0.3.1 on saviii/morse-releases). Not in this repo: a landing page, and
  whether ten testers have it. The assistant release hold stays in place. See
  `SCOPE.md` for the limited development exception.
- **Week 4, launch:** started. The repo went public on 2026-12-15; the demo video and posts are still to do.
- **From the Hex comparison:** pasted text is marked transient for clipboard managers, ⌘V is
  pressed by character so Dvorak works, and `just check` flags new network calls the guide's privacy list doesn't name.
  Dictation checks the starting process before paste, recovers partial
  text after missing audio and checks code tokens as well as numbers and negations
  during cleanup. History has app filters. Dictionary holds custom spellings and spoken fixes.
  Pause transcription, a spoken stop and overlapping takes were cut on 2026-12-16.
- **Wake word:** dropped on 2026-12-16; Morse is push-to-talk (`.out-of-scope/wake-word.md`).
- **Assistant model selection** keeps a connection and model ID
  together. In the main window, Settings lists models by task and previews a provider’s
  recommended defaults. Local offers Apple Intelligence for cleanup and downloadable
  Gemma 4 E2B for cleanup. A ChatGPT plan works for cleanup and the assistant in
  every build, including the private beta. The assistant release hold still applies.
- **Stage 2, show me (Ask):** built, then removed once Do it replaced it: ⌥⇧Space asked about
  the front window, the answer was spoken, and marks pointed at what it named. Its marks stay
  in `MorseOverlay` for guide mode.
- **Cut on 2026-12-16 to lean the assistant down:** the board and canvas, walkthroughs, the
  coding review, the Codex, Claude Code and Antigravity brains, actions in Ask (and Exa
  search), the Phonon and Fish Audio voices, Smart Turn and early questions, closers,
  echo cancelling and voice barge-in, and turn timings. Any can come back.
- [Computer-use tracker](computer-use.md) covers active PRs, failure cases,
  measurement and criteria for expanding Do it.
- **Stage 3, Do it:** built. Hold ⌃⇧Space, say what to do, let go. Direct opens, file searches and named presses can run locally. For screen tasks the planner (the
  assistant's model) sees the whole screen and the front app's numbered controls and streams
  one command per line, each run as it arrives (`MorseDo`). Background mode acts through Cua
  Driver without taking the pointer (ADR 0094); Drive mode is opt-in. A safety gate before
  every step that could commit asks Morse's rules, then the decision model. A message needs
  explicit approval of a verified draft. Deletions and payments wait on a 3-second countdown. Esc twice stops. It replaced Control's fixed command parser.
  Apps with an interface of their own are driven through it before the screen (ADR 0092):
  `calendar find` reads every calendar on the Mac through EventKit, and a spoken calendar
  question is answered in one planner call. `calendar add` and `calendar move` change events
  ("undo that" takes the last change back on the Mac); a move that tells invitees waits on the
  countdown. Unverifiable drafts are left for manual sending.
- **Assistant:** hold the shortcut for one spoken request or type in chat. Replies use text, visual marks and captioned drawings.
- **In progress on other branches:** skipping cleanup when there's nothing to clean, and research on speech providers and local models.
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
| Speech to text | Parakeet Unified (transcribe.cpp), other Parakeets (FluidAudio), Cohere Nano (MLX), Whisper (WhisperKit), Apple | Deepgram, AssemblyAI, OpenAI, ElevenLabs, Groq |
| Language model, per job: cleanup, agent | Cleanup: Apple Intelligence, downloaded Gemma 4 E2B or a local server. Agent: none yet | Anthropic, OpenAI, Gemini, OpenRouter, anything OpenAI-compatible |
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
justfile                  just check · just test · just run · just beta
project.yml               XcodeGen: generates the Xcode project, so nobody edits .pbxproj
App/                      the thin Mac app: menu bar, windows, permissions, settings
Packages/MorseKit/        the logic, one Swift target per part: shared services (models,
                          speech, audio, keys, the screen, drawing), features
                          (dictation, the assistant) that never use each other, and the
                          shell (the app's own take logic), listed at the top of Package.swift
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
5. Agents build each slice in its own worktree and open a pull request from the template
   (`.github/pull_request_template.md`): what changes for you, proof, docs, risk. GitHub
   checks it; you approve; it merges.
6. A mistake that repeats becomes a check in `just check`, not a new instruction.

**concept-loop** designs a surface whose shape is still open, **release** and **qa** cut a
release (you hold the keys). You start these by name (`/grill-me`, `/release` …): agents
don't load them on their own. An instruction ablation on 2026-12-15 found agents doing
tickets never opened the other project skills, and a short root `AGENTS.md` did as well as
the 26 KB one.

Guardrails: a Claude Code hook blocks force-push and other destructive git commands, another
blocks a push whose changed Swift fails CI's `swift format lint`,
GitHub refuses pushes to `main`, and GitHub runs `just check` on every pull request.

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
