---
status: accepted
date: 2026-12-15
deciders: [Savi, coordinator]
area: [release, process]
supersedes: [0067]
extends: [0059, 0068, 0048]
related: [0015, 0060]
code: [.github/workflows/beta.yml, .github/workflows/checks.yml, scripts/ci-setup.sh, scripts/guards.sh, justfile]
---

# 73. Betas and checks build on GitHub's free Macs now that Morse is public

**Context.** ADR 0067 moved beta builds to Savi's MacBook as a self-hosted runner because
GitHub bills Mac minutes on private repositories and the account's payment had failed. The
MacBook runner timed out on its first beta. On 2026-12-15 Savi made
`minor-inventions/morse` public (MIT, as it always was). GitHub's standard hosted runners
are free and unlimited for public repositories, and `xcode-27` is one of them: it had
already built, signed, notarized and published a beta in 19 minutes with Xcode 27.1 (run
49459305282) before billing stopped it. The research is in
[open-source-and-free-runners.md](../research/open-source-and-free-runners.md).

Before the switch, Savi deregistered the MacBook runner and deleted its `morsebeta` user,
moved all seven release secrets into the `beta-release` environment (none are repository
secrets), checked `RELEASES_TOKEN`'s scope, and set Actions to require approval before any
workflow runs for an outside contributor.

**Decision.** This replaces ADR 0067. When a beta builds, who can ask and what lets it
publish stay as ADR 0068 set them; the `beta-release` environment and its keys stay as
ADR 0048 and 0059 set them. ADR 0068's runner setup script is gone with the runner.

- **Betas.** `beta.yml` runs on GitHub's `xcode-27` standard runner, a fresh machine for
  each job that GitHub throws away after it. Still `workflow_dispatch` only, still only on
  `refs/heads/main` of `minor-inventions/morse`, still `environment: beta-release`, and
  `release.sh` and `beta_publish.py` still refuse any other event, ref or repository. The
  job times out after 60 minutes.
- **Xcode policy.** Betas and checks use the newest release Xcode 27.x installed on the
  image, at least 27.1, picked by path (`scripts/ci-setup.sh`), never a beta or RC. The
  image's default can lag its newest, so the script selects it and the log prints which.
  There's no exact pin any more: until the image gets the Xcode the maintainers' Macs run,
  a beta may be built with an older minor version than `just check` was. A newer major
  Xcode means a new image label, changed here on purpose.
- **Checks on pull requests.** `checks.yml` runs `scripts/check.sh --unsigned` (what
  `just check --unsigned` runs) on every pull request and every push to `main`, on the
  same runner, with `contents: read`, no secrets and no environment. A newer push cancels
  the run it replaces. It can't run the signed build: that needs Savi's Apple Development
  identity, and a fork's pull request gets no secrets. The pre-push hook, which runs the
  signed check on a maintainer's Mac, stays as it is. Tests that need a real Mac
  carry `.needsRealMac(why)` and skip on CI: three read text off a picture with Vision's
  accurate recognition, which fails with `nilError` on the runners' paravirtual GPU (the
  fast one works there). `scripts/check.sh` lists every such skip on CI, and the pre-push
  hook still runs them all. Timing tests wait on order or conditions, or time themselves
  against reference work run beside them, so a slower machine can't fail them.
- **No self-hosted runners.** Anyone can open a pull request on a public repository, and a
  workflow it adds can ask for any runner label. So no workflow uses a self-hosted runner:
  `scripts/guards.sh` fails any `runs-on` that names `self-hosted`, is a list, a group or
  an expression. Every workflow run from an outside contributor waits for a maintainer's
  approval, and even then it gets no secrets.
- **Contributors' commits.** Commits from here on use a GitHub `noreply` address, not a
  personal one. Older commits keep the addresses they have; rewriting history wouldn't
  remove them from the pull request refs GitHub keeps.

**Considered.** Installing Xcode 27.3 at job time, to match the maintainers' Macs: the
only tool that downloads Xcode needs an Apple ID in CI, and caching the `.xip` on a public
repository would redistribute Xcode, which Apple's licence forbids. Waiting for 27.3 with
the MacBook as a stopgap: that runner had already timed out, and Savi didn't want it. Other
free CI services: small Mac tiers, and the signing secrets in a second place.

**Consequences.** Betas and pull request checks cost nothing and need no Mac of ours to be
on. The signing keys now live in two places again, the release keychain and GitHub's
`beta-release` environment, and on a GitHub machine for the minutes a beta signs. A beta
can be built with an older minor Xcode than developers use; when the image gets the newer
one, the next beta picks it up with no change here. A hosted Mac has 3 cores, 7 GB of
memory and 14 GB of disk, so a pull request check is slower than one on a maintainer's Mac,
and up to 5 Mac jobs run at once. Revisit if GitHub starts charging public repositories for
these runners, if the repository goes private again (self-hosted would then need ADR 0067's
rules back), or if a check needs secrets, which would have to stay off pull requests from
forks.
