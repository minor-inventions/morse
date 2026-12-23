---
code: [scripts/release.sh, scripts/promote.sh, scripts/beta_publish.py, Packages/MorseKit/Sources/MorseShell/Settings/UpdateFeed.swift, Packages/MorseKit/Sources/MorseShell/Settings/UpdateStatus.swift, App/Updates.swift, App/UpdateSettings.swift, project.yml]
---

# 84. Updates come from one GitHub feed, signed with a key every copy trusts

Morse updates through Sparkle from the public repository `minor-inventions/morse-releases`:
the stable feed is `releases/latest/download/appcast.xml` there, and the opt-in feeds are
`beta/appcast.xml` and `development/appcast.xml` on its main branch, served from `raw.githubusercontent.com`. We chose
GitHub releases over a server of our own: there's nothing to run or pay for, and no list of
who checked. The cost is that every installed copy has the feed addresses, the Sparkle EdDSA
public key (`MORSE_UPDATE_PUBLIC_KEY` in `project.yml`), the bundle id `fyi.savi.morse` and
the Developer ID team `7V37E9XS66` built in, and none of them can simply change:

- Moving the feed takes one last release at the old address whose build points at the new
  one. The repository started as `saviii/morse-releases`, and copies from 0.3.6 and earlier
  still reach it through GitHub's redirect, so never create a repository with that name.
- The feed and the DMG must verify against the shipped key. A lost or leaked private key
  can't be swapped: only an update signed with the old key can move copies to a new one.
- macOS ties Microphone and Accessibility grants to the bundle id, the team and the kind
  of certificate (Developer ID), so a release signed any other way makes every user grant
  them again.

Builds made on a Mac are Morse Dev, another id (ADR 0088): they have no feed address and never
check.
