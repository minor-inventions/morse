---
status: superseded
superseded-by: [0080]
date: 2026-12-15
deciders: [coordinator]
area: [release, process]
extends: [0073]
related: [0015, 0059]
code: [justfile]
---

# 79. Without Savi's signing identity the pre-push hook runs the unsigned check

**Context.** ADR 0073 left the pre-push hook running the signed `just check`. The project
signs with Savi's Apple Development identity (team `7V37E9XS66`), so only a Mac that has
that identity and its private key can pass the check. Every other maintainer's Mac fails at
the app build. On 2026-12-15 the MacBook Pro used for checks failed twice with `No signing
certificate "Mac Development" found ... with a private key` (exit 65). That held a reviewed
branch even though all 1,219 tests had passed in the unsigned check on the same commit.
Betas no longer need a maintainer's Mac: GitHub builds and signs them with the
`beta-release` keys (ADR 0073). GitHub also runs `scripts/check.sh --unsigned` on every
pull request.

**Decision.** This changes one line of ADR 0073: what the hook runs.

- `just setup --unsigned` marks a clone as having no signing identity
  (`git config morse.unsignedPush true`). Its pre-push hook then runs `just check
  --unsigned` and prints that it did. A plain `just setup` clears the mark.
- With Savi's identity, the hook still runs the signed check, as before.
- A pull request says which check passed before the push. Whichever ran, GitHub's
  unsigned check must pass before it merges.
- Releases and betas are unchanged. `just release` still needs Savi's keys, and betas
  still sign on GitHub.

**Consequences.** A maintainer without Savi's identity can push once the same checks GitHub
runs have passed on their Mac. What the unsigned check skips is the signing step for a Debug
build. A problem there, like a broken entitlement, shows up at the next beta or signed run
instead of before the push. If signing problems start reaching `main`, we would add a signed
build on GitHub for maintainers' branches.
