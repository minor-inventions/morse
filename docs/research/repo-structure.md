# Repo structure: how Morse compares, and what would make it easier for agents

Research from 2026-12-08, at `main` 61b80fd (#68). The question: Morse is built almost
entirely by parallel Claude Code sessions, each in its own worktree, with `just check` on
Savi's Mac as the only CI. What about the repo's shape helps those sessions, what trips them
up, and what do the best agent-built repos do that we don't?

The short answer: the foundations are good. The logic lives in a SwiftPM package, the app
project is generated, skills are in the shared `.agents/skills` format, and there's a
privacy guard. The problems are smaller and more mechanical than that. "Must pass before
every commit" is a sentence, not a check. One file takes most of the edits. A few scripts
assume they're the only session on the Mac. And the rules agents most often break are
written in prose, where nothing enforces them.

## What we already do well

- **Logic in a package, app thin.** Nine `MorseKit` targets with a dependency graph you can
  read in [`Package.swift`](../../Packages/MorseKit/Package.swift). 368 tests in 75 suites
  run in about a second. VoiceInk, Ice and Ghostty keep everything in one big app target;
  NetNewsWire's `Modules/` and CodexBar's SwiftPM layout are the closest to ours.
- **Generated Xcode project.** `project.yml` plus XcodeGen means no `.pbxproj` conflicts.
  The other Mac apps studied got the same result through Xcode 16's synchronized folders.
- **AGENTS.md is canonical and short.** 113 lines, under Anthropic's 200-line advice and
  far under Codex's 32 KiB budget. Skills sit in `.agents/skills`, which Codex reads
  natively and Claude Code reads through the `.claude/skills` symlink.
- **A real workflow, written as skills.** grill-me → to-spec → to-tickets → tdd →
  code-review → pr, with issue labels (`spec`, `ready-for-agent`, `needs-savi`) that the
  PR history actually follows (#25 to #34, #35 to #42).
- **Checkable rules.** `no-audio` and the new `network-guard` turn privacy rules into
  failing checks. hex has a similar but stronger gate (below), and nobody else studied has
  one.
- **Decisions are written down.** 13 ADRs with an index, an out-of-scope folder, and a
  docs map with a "read it when" column.

## Gaps, with evidence

### 1. "`just check` must pass before every commit" isn't enforced

- Nothing runs it. There's no git hook, and the only remote config,
  [`.github/workflows/check.yml`](../../.github/workflows/check.yml), is stale. Actions is
  off, and the workflow runs only tests and format, not `no-audio`, `network-guard` or the
  app build. It hasn't changed since #2. An agent reading `.github/` would think a gate
  exists that doesn't.
- When it does run, it's noisy. A passing `just check` on a warm build took 21 s here and
  printed 1,388 lines, mostly one line per test plus two compiler warnings. That output
  goes straight into an agent's context. A pass should say "pass".
- There's one gate size. The quick loop (`swift test --filter`) is mentioned in AGENTS.md,
  but there's no named middle step like "format, guards and the tests for what I touched".

### 2. One file takes most of the edits

Since the Swift rebuild, `main` has 44 commits (one per PR). The files most of them touched:

| File | Commits touching it | Lines |
|---|---|---|
| `App/AppModel.swift` | 25 of 44 | 821 |
| `AGENTS.md` | 18 | 113 |
| `App/Snapshots.swift` | 16 | 358 |
| `justfile` | 12 | 130 |
| `App/SettingsView.swift` | 11 | 518 |
| `README.md` | 9 | 151 |

`AppModel` is one class that handles phase, keys, setup and permissions, recording,
transcription, paste, history, problems, secure input, downloads and the snapshot hooks
(about 60 members). Session notes predicted conflicts there again and again ("AppModel diff
is 2 lines… expect a small conflict with #13"). Branches have carried 15 merge commits to catch up with `main` or with each other. `AGENTS.md` and `justfile` are hot for a different
reason: every new recipe adds a line to both, and the Commands table repeats what
`just --list` already prints.

### 3. Tooling assumes one session per Mac

- **The guardrail hook checks the wrong checkout.**
  [`git-guardrails.sh`](../../.claude/hooks/git-guardrails.sh) decides "you're on main" from
  `$CLAUDE_PROJECT_DIR`. In a worktree session that's still the main checkout, which sits on
  `main`. A session note records the result: any command containing a bare `git push`, even
  inside a heredoc, was blocked from a worktree. Claude Code's docs say `CLAUDE_PROJECT_DIR`
  stays at the original root after entering a worktree and that hooks should read `cwd` from
  their input instead ([hooks](https://code.claude.com/docs/en/hooks)).
- **Skill and hook edits don't take effect until they merge.** Desktop worktree sessions
  load settings, hooks, skills and agents from the main checkout, while CLAUDE.md loads from
  the worktree ([worktrees](https://code.claude.com/docs/en/worktrees)). A PR that changes a
  skill can't be tried on its own branch from the desktop app.
- **App recipes collide.** `just run`, `just install` and the snapshot hooks all start
  with `pkill -x Morse`. A note records two sessions running `MORSE_SNAPSHOTS` at once
  killing each other's app. `just live-test` takes over the keyboard. Nothing makes a
  second session wait.
- **Builds dirty `Package.resolved`.** A note says builds rewrite
  `Packages/MorseKit/Package.resolved`. It has changed in 7 commits, including the
  research-only #65, while `Package.swift` changed in 5.

### 4. The rules agents break most are prose

"New engines go behind the protocol; the app never imports a vendor SDK", "silence never
reaches a model", "Swift 6 strict concurrency, no `@unchecked Sendable` without a comment".
These are all checkable and none is checked. The network guard proved the pattern works.
It runs from the branch under review, though, so a branch can weaken the guard and pass it
in the same diff.

### 5. Common jobs have no recipe

The skills cover process (spec, test, review, PR) but not the jobs that come up again and
again: adding a cleanup provider (#16, #52), adding a speech engine (ADR 0012 expects
several), cutting a release (#54, #56, #60, #68), writing an ADR. Each session works these
out from scratch, by reading old PRs.

### 6. Release hygiene

- `just release` broke on a fresh checkout (#68: `xcodebuild` started refusing
  `-resolvePackageDependencies` without a scheme). Nothing exercises the script between
  releases. `--dry-run` exists but isn't part of any check.
- `project.yml` says `MARKETING_VERSION: "0.2.0"` while the last tag is `v0.3.4`. The
  release script overrides it at build time, so every Debug build reports the wrong version.
- There's no changelog. Release notes are written at release time (`--notes notes.md`) from
  memory or the PR list.

### 7. Smaller things

- No issue or PR templates. CONTRIBUTING asks for "what you said, what Morse typed, and which
  app"; an issue form would ask for exactly that. The PR body format lives only in the `pr`
  skill.
- PR screenshots: agents can't drag images into a PR, so they push them to a `pr-assets`
  branch. That branch was deleted once after #15 merged and #15's images broke (session
  note). The `pr` skill doesn't mention the branch.
- One test target depends on all nine modules, so `swift test --filter X` still builds
  everything. It's fast today (warm build 7 s), so this isn't urgent.
- `emil-design-eng` is 674 lines, over the 500-line SKILL.md advice
  ([skills](https://code.claude.com/docs/en/skills)), and written for CSS.
- Two compiler warnings (`TraceTests.swift:10`, `SettingsView.swift:241`) pass silently.

## What the best repos do

I looked at hex, five agent-tool repos and five Mac apps, plus current guidance from
Anthropic, OpenAI and agents.md. Every claim links to the file.

### hex ([anomalyco/hex](https://github.com/anomalyco/hex), `dev`)

[`docs/research/hex-comparison.md`](hex-comparison.md) covers the product. On repo shape:

- **One check script with stages and a filter.**
  [`scripts/check`](https://github.com/anomalyco/hex/blob/dev/scripts/check) runs fmt, a
  code-shape check, clippy with `-D warnings` and nextest, takes a test filter, and gives
  each stage its own exit code.
- **A file-size ratchet.**
  [`code-shape.py`](https://github.com/anomalyco/hex/blob/dev/scripts/code-shape.py) keeps
  source files under 800 lines (hard cap 1,500). The exceptions are listed in
  [`file-size-exceptions.txt`](https://github.com/anomalyco/hex/blob/dev/scripts/file-size-exceptions.txt),
  and their limits can only go down.
- **An agent policy gate that reads the base branch's copy of itself.**
  [`agent-policy/check.ts`](https://github.com/anomalyco/hex/blob/dev/.github/agent-policy/check.ts)
  flags new URLs, network APIs, process spawning, `unsafe`, and edits to build files or
  AGENTS.md. It runs the base branch's version, so a PR can't loosen its own rules. That's
  our network guard plus one idea we don't have yet.
- **Invariants tied to named tests.**
  [AGENTS.md](https://github.com/anomalyco/hex/blob/dev/AGENTS.md) (58 dense lines) names
  the test behind each rule, e.g. "every persisted setting has a CLI key".
- **Not worth copying:** a 500k-line single crate with 5,000-line files, merging before
  tests run (it works for them because a merge queue and a bot fleet catch breakage
  afterwards), 240 golden PNGs that must change in the same PR, and 15 workflows.

### Agent tools

- **Zed** ([AGENTS.md](https://github.com/zed-industries/zed/blob/main/AGENTS.md), 187
  lines). A "Rules Hygiene" section says rules are traps to avoid, not maps to follow. A new
  rule has to be non-obvious, seen more than once and specific. Agents don't edit AGENTS.md
  themselves; they propose additions in the PR description. Release notes come from a
  required block in the
  [PR template](https://github.com/zed-industries/zed/blob/main/.github/pull_request_template.md)
  and are scraped at release time, so no shared changelog file collects conflicts.
- **opencode** ([AGENTS.md](https://github.com/anomalyco/opencode/blob/dev/AGENTS.md), 230
  lines, plus 20 nested files such as
  [`packages/core/src/tool/AGENTS.md`](https://github.com/anomalyco/opencode/blob/dev/packages/core/src/tool/AGENTS.md)).
  Running tests from the root fails on purpose, so agents run the package they touched
  ([package.json](https://github.com/anomalyco/opencode/blob/dev/package.json)). A husky
  [pre-push hook](https://github.com/anomalyco/opencode/blob/dev/.husky/pre-push) runs the
  checks. Repo-local skills cover the jobs that come up again and again: unit tests, TUI
  tests, e2e, pull requests
  ([.opencode/](https://github.com/anomalyco/opencode/tree/dev/.opencode)).
- **Codex CLI.** Until September its 320-line
  [AGENTS.md](https://github.com/openai/codex/blob/5e96aabd68dc6194f5ad928cb7f5d0bc71b72df9/AGENTS.md)
  had a test order (`just test -p <crate>` first, full suite only when core changed), a
  change-size cap (800 lines) and "target modules under 500 lines". Then
  [#49713](https://github.com/openai/codex/pull/49713) deleted the root file and all
  repo-local skills without saying why. Five small nested files survive, each a single trap
  (e.g. [no sleeps in tests](https://github.com/openai/codex/blob/main/codex-rs/code-mode-host/AGENTS.md)).
  The lesson I take: a big agent layer is not settled practice, so keep ours small and
  make sure each piece earns its place.
- **goose** ([AGENTS.md](https://github.com/aaif-goose/goose/blob/main/AGENTS.md), 132
  lines). Commands grouped by build, test and lint, and a "Never" list.
  [CLAUDE.md](https://github.com/aaif-goose/goose/blob/main/CLAUDE.md) is a one-line
  `@AGENTS.md` import. A
  [Justfile](https://github.com/aaif-goose/goose/blob/main/Justfile) with `bump-version`,
  `tag` and `release-notes` recipes.
- **anthropics/claude-code.** Repo-local
  [commands](https://github.com/anthropics/claude-code/tree/main/.claude/commands) with an
  `allowed-tools` allowlist and `!git diff` context, and a script that enforces the CLAUDE.md
  rules ([check_workflow_hardening.py](https://github.com/anthropics/claude-code/blob/main/.github/scripts/check_workflow_hardening.py)).
- **Aider.** Dormant since May, but
  [`update-history.py`](https://github.com/Aider-AI/aider/blob/main/scripts/update-history.py)
  has an agent write the changelog from the git log at release time. A
  [pre-commit config](https://github.com/Aider-AI/aider/blob/main/.pre-commit-config.yaml)
  runs the formatters.

### Mac apps

- **CodexBar** (steipete, heavily agent-built).
  [AGENTS.md](https://github.com/steipete/CodexBar/blob/HEAD/AGENTS.md) is 54 lines. It
  records owner rulings next to the rule, with the issue number, so agents don't
  re-argue them. It also has agent safety rules: never run a check that pops a Keychain
  prompt, and confirm the menu bar icon is on screen before trusting a click. A
  [gatekeeper test](https://github.com/steipete/CodexBar/blob/HEAD/Tests/CodexBarTests/ProviderArchitectureGatekeeperTests.swift)
  exists "for honest mistakes by future contributors and AI agents". A
  [release skill](https://github.com/steipete/CodexBar/blob/HEAD/.agents/skills/release-codexbar/SKILL.md),
  `make test-fast FILTER=`, a
  [repo-size check](https://github.com/steipete/CodexBar/blob/HEAD/Scripts/check_repository_size.sh),
  and a [CHANGELOG](https://github.com/steipete/CodexBar/blob/HEAD/CHANGELOG.md) with an
  "Unreleased" section filled in per PR.
- **Ghostty.** Root [AGENTS.md](https://github.com/ghostty-org/ghostty/blob/HEAD/AGENTS.md)
  is about 45 lines, with about ten nested ones per area, e.g.
  [`macos/AGENTS.md`](https://github.com/ghostty-org/ghostty/blob/HEAD/macos/AGENTS.md). A
  read-only [review command](https://github.com/ghostty-org/ghostty/blob/HEAD/.agents/commands/review-branch).
- **NetNewsWire.** 18 local packages under `Modules/`;
  [CLAUDE.md](https://github.com/Ranchero-Software/NetNewsWire/blob/HEAD/CLAUDE.md) is
  about 80 lines with "passing tests doesn't mean the bug is fixed". The Sparkle release is
  a [manual checklist](https://github.com/Ranchero-Software/NetNewsWire/blob/HEAD/Technotes/HowToDoMacSparkleRelease.markdown).
- **VoiceInk** (dictation). One 419-file app target, no agent files, no CI. Its
  [release.sh](https://github.com/Beingpax/VoiceInk/blob/HEAD/scripts/release.sh) checks
  that the version inside the mounted DMG matches Info.plist, a cheap check worth taking.
- **Ice.** One app target, lint-only CI. Not much to take.

### Guidance

- **Size and content.** Anthropic: keep CLAUDE.md under 200 lines, because "longer files
  consume more context and reduce adherence". Put in exact commands, how to run one test,
  misleading parts of the code, and anything corrected twice. Leave out architecture and
  file layout, which Claude reads for itself
  ([memory](https://code.claude.com/docs/en/memory),
  [best practices](https://code.claude.com/docs/en/best-practices)).
- **Make must-happen rules deterministic.** "If something has to happen every time, make it
  a hook" ([best practices](https://code.claude.com/docs/en/best-practices)).
- **Nesting.** The nearest AGENTS.md wins ([agents.md](https://agents.md)). Codex
  concatenates root to cwd, capped at 32 KiB
  ([Codex](https://developers.openai.com/codex/guides/agents-md)). Claude Code loads nested
  files when it touches that folder, and `.claude/rules/*.md` with `paths:` load only for
  matching files ([memory](https://code.claude.com/docs/en/memory)).
- **Skills.** Under 500 lines, details in linked files; `disable-model-invocation: true` for
  workflows with side effects like releasing
  ([skills](https://code.claude.com/docs/en/skills),
  [Agent Skills](https://www.anthropic.com/engineering/equipping-agents-for-the-real-world-with-agent-skills)).
- **Context.** Aim for the smallest set of high-signal tokens; tools shouldn't overlap
  ([context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents)).
  A 1,388-line passing check works against that.
- **llms.txt** ([llmstxt.org](https://llmstxt.org)) is for websites read at inference time.
  AGENTS.md plus `docs/README.md` already do that job for the repo. Skip it until Morse has
  a docs site.

## What not to copy

- hex's merge-first, test-later flow. It needs remote CI and a bot fleet, and we have
  neither.
- Golden-image tests that must change in the same PR, and PR proof images committed to
  `main` (CodexBar). Binary conflicts and history bloat.
- Anti-contributor machinery: Zed's "remove this line to confirm" banner, opencode
  auto-closing large PRs, Ghostty's vouch system, goose's issue-state gate. These are for
  repos with many outside contributors. Morse has one owner.
- A committed appcast in the main repo (VoiceInk, NetNewsWire). Ours lives in
  `morse-releases`, which is better.
- Conventional-commit titles. Ours are written for Savi ("Home keeps the last 7 days of
  what you said"), and the `pr` skill depends on that.
- CODEOWNERS, SwiftLint on top of swift-format, Bazel, multi-workflow CI. Overhead for one
  maintainer.
- A huge AGENTS.md full of domain essays (opencode's Session Core section, hex's paragraph
  invariants). They go stale and every session edits them, so they turn into a conflict
  hotspot.

## Ranked improvements

Effort: S is under a session, M is one session, L is several. "For" says who mainly gains.

| # | Improvement | Effort | Payoff | For |
|---|---|---|---|---|
| 1 | **A gate that actually runs.** Versioned git pre-push hook running `just check`; `just setup` installs it; quiet output (failures and a one-line summary only); delete the stale Actions workflow | S | Every PR is checked, not just the ones where the agent remembered. Saves context on every run | Both |
| 2 | **Split `AppModel.swift`** into extensions by concern (history, setup and permissions, problems, snapshot hooks, keys), move testable logic into MorseKit, and add a file-size ratchet to `just check` | M | Fewer merge conflicts in the file 25 of 44 PRs touched; more of the app under unit tests | Agents |
| 3 | **Worktree-safe tooling.** Guardrail hook reads `cwd` from its input; app-touching recipes (`run`, `install`, `live-test`, snapshots) take a machine-wide lock; `Package.resolved` changes only with `Package.swift` | S | Removes three failure modes seen in session notes | Agents |
| 4 | **Architecture tripwires.** A `just guards` step: App imports no vendor SDK, only `MorseSpeech` imports FluidAudio, network APIs only in `MorseModels` (true today; Sparkle does its own fetching), every `@unchecked Sendable` has a comment. Run `network-guard` from `origin/main`'s copy | S | The rules agents break become failing checks, like the network guard | Agents |
| 5 | **Task skills** for the jobs that come up again and again: `add-cleanup-provider`, `add-speech-engine`, `release` (side effects, so user-invoked only), `adr` | M | Sessions stop rediscovering these from old PRs; releases follow one path | Agents |
| 6 | **Release hygiene.** `just release-check` (dry run, `bash -n`, version-in-DMG check) runs inside `just check` when `scripts/release.sh` or `project.yml` changed; `MARKETING_VERSION` tracks the last tag; a `CHANGELOG.md` with an Unreleased section, filled in by the `pr` skill and fed to `--notes` | S–M | No more #68-style surprises on release day; notes aren't written from memory | Both |
| 7 | **AGENTS.md diet and rule hygiene.** Swap the Commands table for the five commands that matter plus "`just --list` for the rest"; drop the Layout table, or keep three lines and move per-target notes to `Packages/MorseKit/AGENTS.md`; add a "Gotchas" list taken from session notes; add a Zed-style bar for new rules, with owner rulings tagged with the PR number | S | Less churn on the second-hottest file; agents get traps instead of maps | Agents |
| 8 | **Quick tier.** `just quick`: format check on changed files, guards, and `swift test --filter` for the suites matching changed targets. AGENTS.md says to use it while iterating and `just check` before pushing | S | Faster inner loop | Agents |
| 9 | **Docs index check.** Fail if a file in `docs/` or an ADR has no row in `docs/README.md` | S | Keeps the "every PR fixes its docs" rule honest for the part that can be checked | Both |
| 10 | **Issue form and PR template.** Bug form asking what you said, what Morse typed and which app; PR template matching the `pr` skill's headings | S | Better reports from testers; outside PRs look like ours | Humans |
| 11 | **Durable PR screenshots.** Document the `pr-assets` branch in the `pr` skill and protect it from deletion | S | No more broken images in old PRs | Humans |
| 12 | **Per-target test targets** (`MorseCoreTests`, `MorseModelsTests`, …) | M | Targeted runs build less; tests can't lean on modules they shouldn't. Low priority while warm builds take 7 s | Agents |

Considered and dropped: llms.txt (no docs site), SwiftLint (swift-format covers us),
CODEOWNERS (one owner), a Claude Code Stop hook running tests (a git hook covers every tool,
not just Claude, and hook timeouts default to 600 s), and nested AGENTS.md for `App/` (too
small to need one).

## Top five, as briefs

Each brief is one session, on its own branch, with `just check` before the PR. Briefs 1, 3
and 4 each add a few lines to `justfile` and AGENTS.md, so run them one after another or
expect small conflicts there. Brief 2 rewrites most of `App/`, so start it when no other App
PR is open. Brief 5 goes last so the skills can point at the guards.

### Brief 1: a gate that actually runs

**Why.** AGENTS.md says `just check` must pass before every commit, but nothing runs it, and
the only CI config (`.github/workflows/check.yml`) is stale and off. A passing run prints
1,388 lines into an agent's context.

**Do.**
- Add `.githooks/pre-push` that runs `just check` and blocks the push on failure.
- Add `just setup`, which runs `git config core.hooksPath .githooks`. Mention it in README's
  build steps and in CONTRIBUTING.
- Worktrees share `.git/config`, so one `just setup` covers every worktree. Check that it
  does.
- Make `just check` quiet by default: each stage prints one line (`lint ok`, `tests: 368
  passed`), and only a failing stage prints its full output. `just check --verbose` keeps
  today's output.
- Show the compiler warnings as one count line. Decide whether warnings fail the check; I'd
  say yes, after fixing the two that exist today.
- Delete `.github/workflows/check.yml`. Say in AGENTS.md that the pre-push hook is the CI.

**Done when.** A push with a format error is refused locally. A passing `just check`
prints fewer than 15 lines. `.github/workflows/` is gone. README, CONTRIBUTING and AGENTS.md
say how the gate works.

### Brief 2: split AppModel

**Why.** `App/AppModel.swift` is 821 lines with about 60 members, and 25 of the last 44 PRs
touched it. It's where parallel sessions collide, and most of it can't be unit-tested
because it's in the app target.

**Do.**
- Move code without changing behaviour. Split `AppModel` into extensions in
  `App/AppModel/`: `+History`, `+Setup` (mic and Accessibility), `+Problems` (including
  secure input), `+Keys`, `+Snapshots` (the `#if DEBUG` hooks), and the core (phase, listen,
  finish, transcribe, paste).
- Anything that decides something without AppKit (status text, when to show a problem, the
  history rules) moves into MorseKit with tests first (`tdd`).
- Add a file-size check to `just check`: Swift files under 400 lines, with an exceptions
  file whose limits can only go down, like hex's. `SettingsView.swift` (518) and
  `PillPanel.swift` (477) start in the exceptions file.

**Done when.** No file in `App/` is over 400 lines unless it's listed in the exceptions
file. `just check` and `just live-test` behave as before; put before-and-after key release →
paste medians in the PR. The AGENTS.md Layout row for `App/` names the new folder.

### Brief 3: worktree-safe tooling

**Why.** Three failures in session notes come from scripts that assume one session per Mac:
- The guardrail hook blocked pushes from worktrees, because it read the branch of
  `$CLAUDE_PROJECT_DIR`, the main checkout.
- Two snapshot runs killed each other's app.
- Builds rewrite `Package.resolved`, so it shows up in unrelated PRs.

**Do.**
- In `.claude/hooks/git-guardrails.sh`, take the repo root from the hook input's `cwd`
  (`git -C "$cwd" rev-parse --show-toplevel`), falling back to `$CLAUDE_PROJECT_DIR`. Add a
  small shell test: feed it JSON with a worktree `cwd` on a feature branch and on `main`.
- Wrap `run`, `install`, `live-test`, `live-test-release` and snapshot runs in a lock, e.g.
  `mkdir ~/Library/Caches/fyi.savi.morse/app.lock`. A second session waits with a message
  saying which worktree holds the lock, or fails fast with `--no-wait`.
- Add a check that fails when `Packages/MorseKit/Package.resolved` changed against
  `origin/main` but `Package.swift` didn't. Tell agents to `git checkout` it.
- Note in AGENTS.md that skill and hook edits only take effect in desktop worktree sessions
  after they merge to the main checkout (Claude Code worktree docs). Test them from a CLI
  `claude -w` session first.

**Done when.** A push from a worktree on a feature branch gets through the hook, and one on
`main` is blocked; the shell test shows both. Two `just run`s at once queue instead of
killing each other. A PR that only touches docs can't carry `Package.resolved`.

### Brief 4: architecture tripwires

**Why.** The network guard showed that a rule turned into a check stops being broken. The
other rules agents could break are still prose. Also, the guard runs from the branch under
review, so a PR can weaken it in the same diff.

**Do.** Add `scripts/guards.sh` (or a Swift Testing suite, `ArchitectureTests`, which
scans sources), run from `just check`:
- `App/` imports no vendor SDK: no `FluidAudio`, no future vendor modules.
- Only `MorseSpeech` imports `FluidAudio`.
- `URLSession` and other network APIs appear only in `MorseModels`, outside comments (true today).
- Every `@unchecked Sendable` has a comment on the same or the line above.
- Every `SpeechToText` call site is behind a loudness check. If that's too fuzzy to grep,
  test it in `PipelineTests` instead.

Then change `just network-guard` to run `git show origin/main:scripts/network-guard.sh`,
falling back to the local copy when it's missing. Each failure message says which AGENTS.md
rule it enforces and how to fix it.

**Done when.** A scratch branch that adds `import FluidAudio` to `App/` fails `just check`
with a message naming the rule. A branch that edits `network-guard.sh` to pass everything
still gets checked by `main`'s copy. AGENTS.md Rules each say "checked by …" where a check
exists.

### Brief 5: task skills for the jobs that come up again and again

**Why.** Adding a cleanup provider (#16, #52), cutting a release (#54, #56, #60, #68) and
writing an ADR each come up again and again, and each session rediscovers them from old PRs.
opencode, CodexBar and Zed all keep skills for exactly these jobs.

**Do.** Add four skills in `.agents/skills/`, each under 120 lines, linking to code and docs
rather than copying them:
- `add-cleanup-provider`: where the preset list lives, the `Cleanup` protocol, Keychain
  naming, ADR 0008's rules on which providers are allowed, which tests to copy, and
  `just test-cleanup`.
- `add-speech-engine`: the `SpeechToText` protocol, ADR 0012, the loudness rule, adding it
  to `just eval` and `just speech-bench`, and the numbers the PR must show.
- `release`, with `disable-model-invocation: true`: wraps `docs/RELEASING.md`. Dry run first,
  then the real run, version check, notes from the changelog, and what Savi does by hand.
- `adr`: next number, template (date, status, context, decision, consequences), the
  `docs/README.md` row, and when the network guard needs one.

List them in `.agents/skills/README.md` and the "How work happens" line of AGENTS.md. Run a
description-overlap check on all skills so two don't claim the same trigger.

**Done when.** A fresh session asked to "add Mistral as a cleanup provider" picks up
`add-cleanup-provider` without being told to. `release` only runs when typed. Each skill was
tried once and the PR says what happened.
