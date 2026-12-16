---
status: accepted
date: 2026-12-15
deciders: [Sree, coordinator]
area: [release, process]
supersedes: [0015]
extends: [0048, 0059, 0068]
related: [0010, 0047, 0073]
code: [.github/workflows/stable.yml, scripts/promote.sh, scripts/beta_publish.py, scripts/release.sh, scripts/release-version.sh, scripts/dispatch.sh, justfile, docs/RELEASING.md]
---

# 83. Stable releases publish a tested beta again, from GitHub, with no Mac involved

**Context.** Betas already built, signed, notarized and published on GitHub's hosted Mac
(ADR 0059, 0073), with copies of the keys in the `beta-release` environment (ADR 0048).
Stable releases didn't. `just release` ran on Savi's Mac. It signed from a release keychain
he unlocked by typing its password (ADR 0015), notarized with a profile in his login
keychain, and needed Finder automation there to arrange the disk image's window. So the
keys existed in two places, and a release needed one person at one computer. The
repository is public and developed by agents, and nothing in it should depend on one
person's machine.

A beta and a stable build differed only in the build number's suffix (`N.1` and `N.99`)
and the disk image's window. The app's version, feeds, key and signature were the same.

**Decision.**

- A stable release is a published beta, unchanged. `just stable 0.4.0-beta.N` starts the
  **Morse stable** workflow on `main`, in the `beta-release` environment. It downloads that
  beta's DMG and feed. It checks the DMG against its update signature, the key in
  `project.yml`, its notarization ticket and Gatekeeper, and the app inside (bundle,
  version, build, Developer ID, team). Then it writes a stable feed for the same file:
  same build, size and signature, no beta channel. It signs that feed with the update key.
  A separate step publishes both as the latest release on `minor-inventions/morse-releases`
  with `RELEASES_TOKEN`, and the last step tags the beta's commit `v<version>` with the
  workflow's own token. Nothing is rebuilt, and the run needs no Developer ID or Apple key.
- No person has to approve it. Anyone who can start a workflow on `main`, agents included,
  can publish a stable release, but only of a beta that is already out and passes those
  checks.
- Every build is a beta, numbered `N.1`; `.99` is gone. Betas take their version from
  `MARKETING_VERSION` in `project.yml` until that version has a stable tag, then the next
  patch, so each version is released once and nobody has to bump it.
- The local release path is gone. That covers the release keychain and its script,
  `just release`, the notary profile and the Finder-arranged disk image. Every DMG has the
  plain window betas already had. `just release-dry-run` still rehearses the build on any
  Mac with an Apple Development identity and a throwaway key.
- The keys exist only in the `beta-release` environment, plus the account holder's
  password-manager backups.

**Consequences.** A release needs no particular Mac, password or person at a keyboard, and
what testers ran is byte for byte what everyone gets. One copy of the keys instead of two
takes the release keychain's open window on Savi's Mac out of the threat model. The
environment is now the only place a job can use them. As ADR 0048 says, a merge to `main`
is as sensitive as holding the keys, and that now covers stable releases too. The disk
image loses its arranged window. The scoreboard is no longer a step a release can't skip:
it's run by choice on any Mac. Revisit with a required reviewer on a separate environment
if a stable release ever goes out that nobody meant to ship.
