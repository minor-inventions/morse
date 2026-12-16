---
status: accepted
date: 2026-12-15
deciders: [coordinator]
area: [process, release]
supersedes: [0079]
extends: [0073]
related: [0060]
code: [.github/workflows/checks.yml, scripts/check.sh, scripts/ci-setup.sh, scripts/guards.sh, justfile]
---

# 80. Pull requests are checked on CI only, in parallel jobs

**Context.** A change went through `just check` three times. The pre-push hook ran it first,
signed, on the maintainer's Mac or the check host. GitHub ran it again, unsigned, on the
pull request, and a third time on the push to `main`. Each GitHub run was one job doing
everything in a row: 16 to 38 minutes on the 3-core `xcode-27` runner (20 runs, 15–16
December). In run 49690606246 the tests took 9.0 minutes, almost all of it compiling MorseKit
and its dependencies (MLX, FluidAudio, onnxruntime), and the app build took 8.7 more,
because `xcodebuild` compiles all of MorseKit again. A docs-only change waited just as long.
The hook needed Savi's signing identity, so ADR 0079 gave other clones an unsigned
variant. Pushes to `main` were already refused by GitHub's ruleset, so the hook's checks
added nothing GitHub didn't run again.

**Decision.** This replaces ADR 0079 and changes one line of ADR 0073: there is no pre-push
hook.

- **CI is the check.** `checks.yml` runs on every pull request and every push to `main`.
  It has three jobs at once. `static` covers formatting, no audio in git, the network guard,
  the ADRs, the guards, `Package.resolved`, and the tests of the Claude Code git hook and the
  beta release script. `tests` runs
  MorseKit's tests and `build` does an unsigned app build; both fail on compiler warnings
  in our code. `scripts/check.sh` runs the same stages locally (`just check`, or
  `just check static`), and nothing runs before a push.
- **GitHub enforces it.** The `main` ruleset requires `changes`, `static`, `tests` and `build`
  to pass before a merge (`changes` too, so a failed change check can't leave the other two
  skipped and passing). A branch doesn't have to be up to date with `main` first; the run on
  `main` catches the rare pair of changes that only fail together. Auto-merge is on: `gh pr
  merge --auto --squash` queues a merge that happens when the checks pass, and the branch
  is deleted after.
- **Docs alone skip the slow jobs.** A change whose files are all Markdown, under `docs/`,
  `.agents/` or `.out-of-scope/` skips `tests` and `build` (the `changes` job decides;
  GitHub counts a skipped job as passed). The static job still checks it. A push to main
  always runs every job: a newer push cancels the run before it, and betas ship from the
  checks on main, so each run there covers the whole tree.
- **The checks run their own copy.** `scripts/from-main.sh` is gone: a pull request that
  changes a check is judged by its own copy, as the rest of `check.sh` always was, and a
  reviewer sees the change in the diff.
- **The 400-line limit is a guard.** No Swift file may pass 400 lines (`scripts/guards.sh`,
  rule 8). The ratchet script and its list of exceptions are gone; the list was empty.
- **Dependencies compile once.** The tests and build jobs cache their build folders
  (`Packages/MorseKit/.build`; the Debug derived data and package checkouts), keyed by the
  Xcode version and `Package.resolved` and `project.yml`, so MLX and the other packages
  compile again only when one of those changes. A pull request reads `main`'s cache, or saves
  its own when the key is new (one that changes the pins); GitHub keeps that one to the pull
  request, so a fork can't change what others build with. The SwiftPM cache's build description names the
  Metal compiler by a path that changes on every runner, so the job deletes it
  (`*.xcbuilddata`) after restoring; what was built stays.
- **Signing isn't checked before a merge.** The Debug build's signing is exercised by
  `just run` and `just install`, and the release signing by every beta. `.needsRealMac`
  tests run in `just test` on any Mac, not on CI.

**Consequences.** Pushing is instant and needs no setup (`just setup` is gone), and a Mac
is never tied up by a check before a push. Measured on PR #205: with all three jobs at once
and no cache, a run took 13.3 minutes (tests 12.9, build 10.8, static 1.1). With the caches
warm it took 6.2 minutes (tests 6.0, of which 3.2 compile our own code and 0.35 run the 1,249
tests; build 3.7; static 0.9). A docs-only change waits for the static job alone, about a
minute. The caches take 3.6 GB of GitHub's 10 GB per repository. What GitHub can't run
(signing with Savi's identity, the 8 `.needsRealMac` tests) is no longer run before a
merge: a broken entitlement shows up at the next `just run` or beta, a missed speed budget
at the next local `just test`. If those start reaching `main`, run them on a schedule on a
real Mac. A failure can still reach `main` when two pull requests pass alone but not
together; the run on `main` catches it after the merge. The check host (ADR 0060) now only
builds and runs the app.
