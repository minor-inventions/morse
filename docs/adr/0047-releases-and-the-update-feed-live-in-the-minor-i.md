---
status: accepted
date: 2026-12-11
deciders: [Savi]
area: [release]
supersedes: []
extends: [0010]
related: [0015]
code: [scripts/release.sh, docs/RELEASING.md, .agents/skills/release/SKILL.md]
---

# 47. Releases and the update feed live in the minor-inventions org

Date: 2026-12-11. Status: accepted.

**Context.** Morse now has a second person cutting releases, Sree. Both repos sat on Savi's
personal account, so everything about releasing went through that one account. Savi made the
GitHub org Minor Inventions (`minor-inventions`) for Morse and later projects, and on
2026-12-11 moved `saviii/morse` and `saviii/morse-releases` into it. Savi and Sree are
both members. `morse` is still private; `morse-releases` is still public.

ADR 0010 builds the feed address into every copy:
`https://github.com/saviii/morse-releases/releases/latest/download/appcast.xml`. It also
says changing that address needs one release that still lives at the old address and
points at the new one.

**Decision.** The feed, the downloads and the release tags live in the org:

- `just release` builds
  `https://github.com/minor-inventions/morse-releases/releases/latest/download/appcast.xml`
  into the app (`RELEASES_REPO` in `scripts/release.sh`) and points the feed's DMG links at
  the same repo. Nothing else about a check changes: same once a day, same single GET, same
  signatures.
- Copies from 0.3.6 and earlier keep asking the old `saviii/` address. GitHub redirects a
  moved repo's links, including release downloads. After the move, the old feed, the old
  `latest` DMG link and the Homebrew cask's versioned DMG link all returned the files, in 2
  or 3 redirects (checked 2026-12-11). So the first release built from this commit doubles as
  the bridge release ADR 0010 asks for. It's published in the org's repo, which the old
  address redirects to, and copies that install it check the new address from then on.
- Nobody creates a repo named `saviii/morse-releases` again. A new repo there would take
  over the redirect, and copies older than the bridge release would stop getting updates.

**Consequences.** Copies that never update past 0.3.6 depend on GitHub's redirect for good.
That costs nothing as long as the rule above holds, and it's the only way they can reach a
new release anyway. Links in old docs and PR references to `saviii/morse` keep working
through the same redirect, so they're left as written. Signing is unchanged: the keys are
still Savi's, in the release keychain (ADR 0015). Sharing them with Sree, or with CI, needs
its own ADR.
