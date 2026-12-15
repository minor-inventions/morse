---
status: accepted
date: 2026-12-14
deciders: [Savi, coordinator]
area: [release, process]
supersedes: []
extends: [0059, 0048]
related: [0015]
code: [.github/workflows/beta.yml, scripts/beta-runner-setup.sh, scripts/beta-runner-check.sh, scripts/beta-runner-clean.sh, scripts/beta-signing.sh, docs/beta-runner.md]
---

# 67. Betas build on Savi's own Macs, as a runner user of their own

**Context.** ADR 0059 builds a signed beta on a GitHub-hosted Mac after every merge to
`main`. Hosted Mac minutes are billed, and once the account's payment failed every push
ended with "recent account payments have failed or your spending limit needs to be
increased". The last beta published was 0.4.0-beta.252, from 3469841. Savi chose to run
the job on his own MacBook instead of paying. The MacBook is already the `just check`
host (`docs/check-host.md`), on Xcode 27.3 (27C47). The repository is private and stays
private.

**Decision.** This replaces only where ADR 0059's job runs. The beta channel, the
`beta-release` environment, the separate publish step and `MORSE_AUTO_BETA` stay as
ADR 0048 and 0059 set them.

- **Which Macs.** The job asks for `[self-hosted, macOS, ARM64, morse-beta]`. Only a Mac
  registered as a runner for `minor-inventions/morse` with the `morse-beta` label can take
  it. Today that is one: Savi's MacBook (Savis-MacBook-Pro-2.local). Nothing runs on a
  GitHub-hosted Mac.
- **Its own user.** On that Mac the runner runs as its own standard, non-admin macOS user,
  `morsebeta`, as a launchd agent in that user's login session (codesign and the keychain
  need a login session, as on the check host). That session stays logged in in the
  background with fast user switching. `morsebeta` is never used for anything else: not
  check-host work, not agents, not a person's own work. The MacBook is also the
  `just check` host, where agents run branch code as `savi`; as a different user they
  can't read the runner's temp folder (release.sh makes it readable only by its owner),
  its processes or its keychains, so the keys stay out of their reach while a beta
  signs, and ADR 0015's promise (no agent signs without Savi's password) keeps holding.
  That only works if the job runs nothing `savi` can change, so its tools come from
  `/usr/bin`, `morsebeta`'s own `~/bin` (XcodeGen, `gh`) and an Xcode owned by root,
  never Homebrew, which `savi` owns.
- **Trust boundary.** The signing secrets (Developer ID `.p12` and its password, the
  Sparkle EdDSA key, the App Store Connect API key) and the releases token reach the
  runner during the job and are decrypted there, as `morsebeta`. Whoever controls that
  Mac while a job runs could sign and publish a bad update that every beta and stable
  copy would install. A runner Mac is therefore as sensitive as the release keychain: it
  belongs to someone with merge rights, stays at its owner's desk, has FileVault on, and
  runs no other runner. A second risk is new with self-hosting: any workflow on any
  branch that asks for these labels runs on that Mac as `morsebeta`, without the secrets
  (the environment still only serves `main`), and could leave something behind for the
  next beta job. Only people and agents with write access can push a branch, and
  `scripts/guards.sh` fails any workflow other than `beta.yml` whose `runs-on` names one
  of the runner's labels or is an expression. That catches an agent's mistake, not
  someone set on getting around it.
- **Nothing persists.** `release.sh --beta-sign` makes a temporary keychain and key
  files in its own temp folder and deletes both from an `EXIT` trap, which INT, TERM and
  HUP reach too, so a failure or a cancel cleans up. The job points `TMPDIR` at the
  runner's per-job temp folder. `scripts/beta-runner-clean.sh` runs as the job's first
  step and again as its last, whatever happened: it drops any leftover beta keychain from
  the search list and deletes it, removes leftover temp folders, and deletes the build
  products (`.build`, the generated project) from the checkout. The checkout itself is
  what the runner keeps between jobs. No artifacts and no caches of ours; Xcode's and
  SwiftPM's per-user caches fill as they do for any build on that Mac, and hold no keys.
  Savi's release keychain is never touched: the beta path never names it. The build and
  signing steps `exec` into `release.sh`, so a cancel's signal reaches its trap; a kill
  that skips the trap is what the cleanup script is for. The temporary keychain is
  only ever in `morsebeta`'s keychain search list.
- **No collisions.** The runner works in `morsebeta`'s home (`~/actions-runner-morse`),
  far from `savi`'s `~/morse-check`, and builds with a derived-data path inside its checkout. It never
  launches Morse, so it doesn't need the app lock. Build and signing run at background
  priority (`taskpolicy -b`) and keep the Mac awake (`caffeinate -i`), so a `just check`
  on the same Mac goes first and the Mac stays usable. One beta job runs at a time; a
  newer push replaces a push still waiting, and manual runs queue apart from pushes.
- **First step checks.** `scripts/beta-runner-check.sh` stops the job, saying what to
  fix, if the runner runs as `savi`, as an administrator or as the user who owns
  Homebrew; if it isn't in a login (Aqua) session; if Xcode isn't the pinned version or
  isn't owned by root; if XcodeGen, `gh`, `git` or `python3` is missing or could be
  changed by another user; or if the Metal toolchain is missing. It installs nothing.
- **No runner online.** The job waits in the queue. GitHub fails it after 24 hours
  waiting. When the Mac comes back, the newest waiting push builds; skipped commits get
  no beta of their own, and the next one includes them.
- **Adding a Mac.** Another Mac joins only when Savi agrees and registers it himself (an
  admin of the repository has to), following `docs/beta-runner.md`, "Adding a second
  Mac", the same steps: its own `morsebeta` user, the same Xcode. Its owner must have
  merge rights and accept the responsibilities above. Each Mac is listed in that doc with its owner. Removing one is
  removing its runner in Settings → Actions → Runners.

**Considered.** Running the runner as `savi`, in his own session: simpler, but agents
run branch code as `savi` on that Mac, so for the minutes a beta signs they could read
the keys. Chief chose the separate user for that reason.

**Consequences.** Betas cost no Actions minutes. They now depend on Savi's MacBook being
on, awake and with `morsebeta` logged in; a closed lid delays betas, it doesn't lose
them. After a restart, someone has to log `morsebeta` in again. Its tools are updated by
hand in its own `~/bin`, not by Homebrew. A beta build
competes with `just check` for that Mac. The keys now live in three places: the release
keychain, GitHub, and briefly the runner Mac. If a runner Mac is lost or suspected
compromised, remove its runner first, then follow ADR 0048's leak steps. Revisit if a
second Mac joins and wants to run other jobs, if the org gets runner groups restricted
to one workflow, or if hosted minutes become free again.
