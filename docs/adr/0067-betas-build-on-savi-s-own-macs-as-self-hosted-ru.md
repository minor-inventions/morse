---
status: accepted
date: 2026-12-14
deciders: [Savi, coordinator]
area: [release, process]
supersedes: []
extends: [0059, 0048]
related: [0015]
code: [.github/workflows/beta.yml, scripts/beta-runner-clean.sh, scripts/beta-signing.sh, docs/beta-runner.md]
---

# 67. Betas build on Savi's own Macs as self-hosted runners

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
  it. Today that is one: Savi's MacBook (Savis-MacBook-Pro-2.local, user `savi`). The
  runner is a launchd agent in his login session, because codesign and the keychain need
  the login session, as the check host does. Nothing runs on a GitHub-hosted Mac.
- **Trust boundary.** The signing secrets (Developer ID `.p12` and its password, the
  Sparkle EdDSA key, the App Store Connect API key) and the releases token reach the
  runner during the job and are decrypted there, as Savi's user. Whoever controls that
  Mac while a job runs could sign and publish a bad update that every beta and stable
  copy would install. A runner Mac is therefore as sensitive as the release keychain: it
  belongs to someone with merge rights, stays at its owner's desk, has FileVault on, and
  runs only this one runner. A second risk is new with self-hosting: any workflow on any
  branch that asks for these labels runs on that Mac as its user, without the secrets
  (the environment still only serves `main`) but with everything else that user can
  reach. Only people and agents with write access can push a branch, and
  `scripts/guards.sh` fails any workflow other than `beta.yml` that names `self-hosted`
  or `morse-beta`, so an agent can't add one by accident.
- **Nothing persists.** `release.sh --beta-sign` makes a temporary keychain and key
  files in its own temp folder and deletes both from an `EXIT` trap, which INT, TERM and
  HUP reach too, so a failure or a cancel cleans up. The job points `TMPDIR` at the
  runner's per-job temp folder. `scripts/beta-runner-clean.sh` runs as the job's first
  step and again as its last, whatever happened: it drops any leftover beta keychain from
  the search list and deletes it, removes leftover temp folders, and deletes the build
  products (`.build`, the generated project) from the checkout. The checkout itself is
  what the runner keeps between jobs. No artifacts, no caches. Savi's release keychain
  is never touched: the beta path never names it.
- **No collisions.** The runner works in its own folder (`~/actions-runner-morse`), never
  in `~/morse-check`, and builds with a derived-data path inside its checkout. It never
  launches Morse, so it doesn't need the app lock. Build and signing run at background
  priority (`taskpolicy -b`) and keep the Mac awake (`caffeinate -i`), so a `just check`
  on the same Mac goes first and the Mac stays usable. One beta job runs at a time; a
  newer push replaces a waiting one.
- **Pinned Xcode.** The job's first real step fails unless `xcodebuild -version` is the
  pinned one, and fails with the fix if XcodeGen or the Metal toolchain is missing. It
  installs nothing on the Mac.
- **No runner online.** The job waits in the queue. GitHub fails it after 24 hours
  waiting. When the Mac comes back, the newest waiting push builds; skipped commits get
  no beta of their own, and the next one includes them.
- **Adding a Mac.** Another Mac joins only when Savi agrees and registers it himself (an
  admin of the repository has to), following `docs/beta-runner.md`, "Adding a second
  Mac". Its owner must have merge rights, the same Xcode, and must accept the
  responsibilities above. Each Mac is listed in that doc with its owner. Removing one is
  removing its runner in Settings → Actions → Runners.

**Consequences.** Betas cost no Actions minutes. They now depend on Savi's MacBook being
on, awake and logged in; a closed lid delays betas, it doesn't lose them. A beta build
competes with `just check` for that Mac. The keys now live in three places: the release
keychain, GitHub, and briefly the runner Mac. If a runner Mac is lost or suspected
compromised, remove its runner first, then follow ADR 0048's leak steps. Revisit if a
second Mac joins and wants to run other jobs, if the org gets runner groups restricted
to one workflow, or if hosted minutes become free again.
