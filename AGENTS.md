# Morse

Open-source macOS dictation, meeting notes and search: ⌥Space dictates, ⌃⇧Space searches.
Direction: `VISION.md`, `docs/PLAN.md`, `SCOPE.md` (ideas already declined: `.out-of-scope/`).

Act as CTO. Say no when warranted. Explain results plainly with proof.
Your user decides scope; update `SCOPE.md`.

## Working here

- For UI bugs use `bug-hunt` and `just hunt` on a free Mac. For field reports use
  `just diagnose [ZIP]`, then `just trace ID [ZIP]`. See docs/development.md.
- See `justfile`. Use `just test --filter`, `just build` or `just snapshots`.
  Bare `swift test` drops Sparkle and KeyboardShortcuts pins. Never run `just check` on Macs.
  CI runs it unsigned on PRs and queued merges. Also do a signed
  `just run` or `just install` for signing, entitlements or permissions.
- Push a branch and use `.github/pull_request_template.md`. Ready internal PRs default to
  auto-merge. Resolve reviews before merging. The queue retests.
  Find missing PRs by head. To track CI use watch_pull_request immediately,
  even at startup. Pass URL or minor-inventions/morse and number. No shell sleeps.
- Hooks block forced pushes, remote deletion, hard resets and forced branch deletion.
  Use `git merge --ff-only`. If `git branch -d` refuses after a squash, leave the branch
  and report it. Never bypass hooks.
- In zsh quote queries and patterns. Use `find` for optional files and brace variables
  before colons (`"${sha}:refs/heads/..."`).
- If a requested skill won't load, read `.agents/skills/<name>/SKILL.md` directly.
- Logic belongs outside `App/`. See `Packages/MorseKit/Sources/`, `Tests/MorseKitTests` and
  `Packages/MorseKit/Package.swift`. Features share only services, never each other.
  `MorseShell` holds app take logic. See `scripts/boundaries.py`.
- See `iPhone/README.md` for the experiment. `Packages/MorseShared/` also ships on Mac.
- New features for both apps: decide in Core as a state machine (state + event + time → commands), like
  `Core/src/key.blood`. Prove its promises in Core tests. Apps only report events and obey.
  `scripts/shared-rules.py` rejects new Swift not listed in `Core/swift.txt`. In review, reject
  decisions added to files already listed.
- Trust code. `docs/README.md` maps docs. `scripts/adr-check.sh` finds relevant decisions in
  `docs/adr/` (surprising, hard to reverse, real trade-offs).

## Judgment no check makes

- Replace superseded ADRs only when the new decision meets the README bar.
- Privacy: the mic and screen run only while the user asked; what they say stays on the Mac and
  out of logs; only model downloads and providers the user chose go online. What leaves the
  Mac is listed in `docs/guide.md`, Privacy: keep it true.
- Speed: measure key release → text pasted. A change that could slow it shows numbers in the PR.
- No unrequested onboarding, badges or settings.
- Fix and list affected docs or say "no docs affected". Review `README.md` for additions and
  removals. If unchanged, say "README unchanged because …". Use only measured numbers.
- On shared Macs use separate worktrees. Start only via
  `just run`, `install`, `snapshots` or `live-test`: they take a lock.
- Lost mic or Accessibility grants? Check signing first. Release keys live only
  in GitHub's `*-release` environments: never read, print or set their secrets.
