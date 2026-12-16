---
status: accepted
date: 2026-12-15
deciders: [coordinator]
area: [release, process]
supersedes: [0068]
extends: [0059, 0073]
related: [0048, 0079]
note: "Asked for by the maintainer on 2026-12-15: betas should follow merges the way Snip Snap's do."
code: [.github/workflows/beta.yml, scripts/beta-ship.sh, scripts/test-beta-ship.sh, scripts/release.sh, scripts/beta_publish.py, justfile]
---

# 82. Betas ship after every merge that changes the app

**Context.** ADR 0068 built betas only when someone asked, because each build then took
Savi's MacBook for twenty minutes. ADR 0073 moved betas to GitHub's free `xcode-27` runner,
so that cost is gone. Asking became the step people forget. On 2026-12-15, PRs #198 to #204
merged and the newest beta (0.4.0-beta.264) had none of them. Snip Snap ships a beta after
each merge whose tests pass, and Morse should work the same way.

**Decision.** This replaces ADR 0068. The runner, the `beta-release` environment, its keys
and the publish steps stay as ADR 0073 set them.

- **After the checks.** `beta.yml` runs when the **Checks** workflow finishes on a push to
  `main` of `minor-inventions/morse` and passed. A pull request's checks, a fork's, or a
  failed or cancelled run never build or publish one, and they wait in a line of their own so
  they can't bump a beta that's waiting.
- **Only what's new.** A small job on Linux decides first (`scripts/beta-ship.sh`). It
  skips the merge when a later commit on `main` also changes the app, because that commit's
  checks will ship it; if those checks fail, nothing ships until the next green merge or
  `just beta`. It also skips when nothing the app builds from has changed since the beta
  testers are offered now, read from `beta/appcast.xml` in `morse-releases`: docs, research, skills, evals, `Tools/` and top-level Markdown
  don't count. Beta N was built from the commit on `main` with N commits in its history,
  which is how the version is numbered.
- **One at a time.** One beta builds at a time. A newer one replaces any still waiting, so
  a burst of merges ships the last one.
- **Asking still works.** `just beta`, or Actions → Morse beta → Run workflow on `main`,
  builds `main` now, whatever changed.
- **A delivery switch.** Automatic betas run only while the repository variable
  `MORSE_AUTO_BETA` is `enabled`, as Snip Snap's run only while
  `SNIP_SNAP_BETA_DELIVERY_ENABLED` is `true`. Any other value, or none, pauses them. Asking
  still works. The variable already exists, set to `disabled` since ADR 0059's switch; it is
  set to `enabled` when this lands.
- **Publishing.** `release.sh` and `beta_publish.py` accept a `workflow_dispatch` or
  `workflow_run` run on `refs/heads/main` of this repository. `beta_publish.py` also reads the
  event and publishes after checks only for a passing push to `main` of this repository.
  Both refuse pushes, pull requests, other refs and other repositories. The feed still refuses an older build than
  it has, so two betas finishing out of order can't go backwards.

**Consequences.** Every merge that changes the app reaches testers about 45 minutes later,
with no one deciding when. A bad merge reaches them too. Pause by setting `MORSE_AUTO_BETA`
to `disabled`, and fix it with the next merge. The checks that gate a beta are the unsigned ones; signing
and notarization are first tried in the beta job itself, and a failure there publishes
nothing. Revisit if testers get more updates than they want, or if betas need a stable
channel's slower pace.
