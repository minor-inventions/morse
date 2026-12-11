---
status: accepted
date: 2026-12-11
deciders: [Savi]
area: [release, process]
supersedes: []
extends: [0015]
related: [0010, 0047]
code: [docs/RELEASING.md]
---

# 48. Copies of the release keys live in a GitHub environment only `main` can use

**Context.** Sree is building automated beta releases: a GitHub Actions workflow that
builds from `main`, signs, notarizes and publishes to `minor-inventions/morse-releases`
(where the releases moved with the org). A workflow can't type the release keychain's password, so ADR 0015's promise
("an agent can no longer sign a release unless Savi types the password") can't hold for
it. The keys have to be somewhere GitHub can hand them to a job. Savi chose to keep his
own Developer ID identity and the existing Sparkle key, rather than mint new ones, so
installed copies keep updating and macOS keeps their permissions.

When this was decided, `main` had no protection on GitHub at all: the only thing stopping
a direct push was a hook on our own Macs (`.claude/hooks/git-guardrails.sh`). Anyone with
write access, or an agent using that access, could have pushed a workflow straight to
`main`.

**Decision.**

- A GitHub Actions environment, `beta-release`, in `minor-inventions/morse`. Only jobs
  running on `main` can use it (a deployment branch policy naming `main`). Jobs from other
  branches and from pull requests never see its secrets.
- `main` is protected by a ruleset, "main: PRs only": changes only through a pull request,
  no force-pushes, no deleting it. Nobody can bypass it, admins included. No approval is
  required, because agents open PRs as Savi and he can't approve his own.
- The environment holds these secrets, and only these:

  | Secret | What it is | Where it comes from |
  |---|---|---|
  | `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD` | The Developer ID Application identity (team `7V37E9XS66`), as a `.p12`, and that file's password | Exported from the release keychain |
  | `SPARKLE_EDDSA_PRIVATE_KEY` | The update key every installed copy trusts | Exported from the release keychain |
  | `APPLE_API_KEY_P8`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` | A new App Store Connect team API key with the Developer role, for notarization only | Made in App Store Connect |
  | `RELEASES_TOKEN` | A fine-grained token: owner `minor-inventions`, only `morse-releases`, Contents read and write, 90 days | Made on github.com |

- Savi does every export and pastes nothing anywhere: the commands in `docs/RELEASING.md`
  ("Copies of the keys in GitHub") send each value straight from his Mac to GitHub and
  delete the files they wrote. Agents still never unlock, export or read the release
  keychain, and never read, print or set these secrets. They may list their names.
- The release keychain stays as ADR 0015 set it up, and `just release` still signs from it.
  The keys now exist in two places instead of one.
- This ADR provisions the keys only. The workflow that uses them, and what betas mean for
  the update feed (ADR 0010), get their own ADR with Sree's PR.

**Consequences.** Anyone who can get a change merged into `main` can write a workflow that
uses the keys, or sends them somewhere. So merging into `main` is now as sensitive as
holding the keys: a PR that adds or changes a workflow using `beta-release` needs a careful
look at where the secrets go. GitHub also becomes a place the keys can leak from, along
with Savi's Mac.

If they leak:

- The Apple API key and `RELEASES_TOKEN` can be revoked in a minute, and new ones made.
- The Developer ID identity can be revoked at Apple. That's a bigger step; ask Apple what
  it does to builds already signed with it before doing it.
- The Sparkle key is the worst case. Every installed copy trusts it, and the only way to
  move them to a new key is an update signed with the old one. Whoever has the leaked key
  can publish one too.

Revisit if a third person gets write access, if the repo goes public, or if we want a
required approval on `main` (that needs a second reviewer besides Savi, or agents opening
PRs under their own account).
