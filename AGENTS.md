# Morse

Open-source macOS voice assistant: ⌥Space dictates, ⌃⇧Space gives a computer command.
Direction: `VISION.md`, `docs/PLAN.md`, `SCOPE.md` (ideas already declined: `.out-of-scope/`).

Savi Singh owns the product. Agents write the code: act as CTO and give honest product advice,
including "no". Explain results to Savi in plain language with proof (screenshots, numbers).

## Finding things

- UI bugs: `bug-hunt` skill, `just hunt` on a free Mac.
- Drawing issues: `just diagnose [ZIP]`, then `just trace ID [ZIP]`. See docs/development.md.
- Recipes: `justfile`. MorseKit: `just test --filter`. Never a bare `swift test`: it drops the app's pins
  (Sparkle, KeyboardShortcuts) from Package.resolved.
- Never run `just check` on Macs. GitHub runs it on PRs and in the merge queue.
  Run only what proves your change
  (`just test --filter`, `just build`, `just snapshots`). CI builds unsigned, so a change to
  signing, entitlements or permissions also gets one signed `just run` or `just install`.
- Push a branch and open a PR using `.github/pull_request_template.md`.
  Ready internal PRs default to auto-merge. Address and resolve review threads before merging.
  The queue retests it.
- Greptile reviews cost money. Label a PR `greptile-review` when you open it only if it sends new
  data off the Mac or asks for a new permission; can send, delete or change something of the
  user's; or touches signing, updates or releases. Leave it off everything else.
- Keep `App/` thin. Mac logic lives in `Packages/MorseKit/Sources/`. Swift Testing can test each target alone.
- `iPhone/README.md` covers the local iPhone experiment. `Packages/MorseShared/` also ships on Mac.
- Each target is a shared service or part of one feature (dictation, the assistant), listed at the
  top of `Packages/MorseKit/Package.swift`. Features share only services, never each other;
  `MorseShell` holds the app's own take logic. `scripts/boundaries.py` checks it.
- Code is the source of truth. `docs/adr/` keeps only decisions that are hard to reverse,
  surprising and a real trade-off; `scripts/adr-check.sh` names the ones covering your files.
  `docs/README.md` maps every doc.

## Judgment no check makes

- Changing what an ADR covers: write a new one if the new decision clears its README's bar,
  and delete the old one.
- Privacy: the mic and screen run only while the user asked; what they say stays on the Mac and
  out of logs; only model downloads and providers the user chose go online. What leaves the
  Mac is listed in `docs/guide.md`, Privacy: keep it true.
- Speed: measure key release → text pasted. A change that could slow it shows numbers in the PR.
- Minimal UI: no onboarding, badges or settings nobody asked for.
- Every PR fixes the docs it makes wrong, in the same PR, and its description lists them (or says
  "no docs affected"). Write only what's true at that commit; no numbers that weren't measured.
- Several sessions share a Mac, each in its own worktree. Start the app only through
  `just run`, `install`, `snapshots` or `live-test`: they take a lock.
- If Microphone or Accessibility grants vanish, check code signing first. Release keys live only
  in GitHub's `beta-release` environment: never read, print or set its secrets.
