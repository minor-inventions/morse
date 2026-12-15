---
status: accepted
date: 2026-12-14
deciders: [Savi, coordinator]
area: [release, process]
supersedes: []
extends: [0059, 0067]
related: [0048]
note: "The runner, its morsebeta user and scripts/beta-runner-setup.sh are gone: ADR 0073 builds betas on GitHub's hosted xcode-27 runner. The on-demand trigger and publishing rules below still hold."
code: [.github/workflows/beta.yml, scripts/beta_publish.py, scripts/release.sh, justfile]
---

# 68. Betas build only when asked, on a runner set up by one script

**Context.** ADR 0059 built a beta after every merge to `main` and published it once the
`MORSE_AUTO_BETA` variable was `enabled`; a manual run only tested. ADR 0067 moved the job
to Savi's MacBook, where every merge now costs a build of the Mac's time and needs
`morsebeta` logged in. Savi wants a beta only when he asks for one. Setting up the runner
was eight manual steps, which he found too much.

**Decision.** This replaces only when ADR 0059's job runs and what lets it publish. The
runner, its user and its trust rules stay as ADR 0067 set them.

- **On demand.** `beta.yml` has one trigger, `workflow_dispatch`. Merges to `main` build
  nothing. `just beta` starts a run on `main` (`gh workflow run`); so does Actions →
  Morse beta → Run workflow. One run at a time, and a newer request replaces one still
  waiting.
- **Asking is publishing.** A requested run on `refs/heads/main` of
  `minor-inventions/morse` signs, notarizes, verifies and publishes. `release.sh` and
  `beta_publish.py` refuse any other event, ref or repository. `MORSE_AUTO_BETA` is
  retired: with no automatic runs left, a second switch would only be one more step to
  forget. There is no run that signs without publishing; `just release <version>
  --dry-run` still rehearses a beta locally without keys.
- **Who can ask.** Anyone with write access to the repository, agents included, can start
  a run. It can only build what is already on `main`, which takes changes only through
  reviewed pull requests (ADR 0048), and the `beta-release` environment still serves only
  `main`. Agents start one only when Savi asks.
- **Setting up a runner.** `scripts/beta-runner-setup.sh` (`just beta-runner-setup`), run by
  the Mac's owner as themselves, does what `docs/beta-runner.md` used to list. It makes
  `morsebeta` a Standard user with `sysadminctl`, which prompts for its password itself;
  the script never sees it, and the user gets no secure token. It downloads XcodeGen,
  `gh` and GitHub's runner as `morsebeta`, each a pinned version whose SHA-256 must match
  before anything is unpacked. The runner then updates itself, as GitHub's runners do; its
  updates come from GitHub, signed as GitHub ships them, and the pin covers only the first
  install. The registration token comes from the owner's own `gh` (or a hidden paste) and
  reaches `config.sh` on its standard input, never on a command line, in output or on disk.
  The script runs every runner command with a clean environment, so none of the owner's
  `PATH` (Homebrew) is saved into the runner's.

**Consequences.** No build happens unless someone asks, so the MacBook only needs
`morsebeta` logged in when a beta is wanted. Merges no longer reach testers by themselves;
Savi decides when. A run can't be used to test signing without publishing; if that's needed
again, add a `publish` input to the workflow rather than a variable. Revisit if betas
should follow merges again, or if someone other than Savi needs to start them.
