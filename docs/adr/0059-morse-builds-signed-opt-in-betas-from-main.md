---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [release, network, process]
supersedes: []
extends: [0010, 0047, 0048]
related: [0015]
code: [.github/workflows/beta.yml, App/StatusView.swift, App/Updates.swift, Packages/MorseKit/Sources/MorseCore/UpdateFeed.swift, project.yml, scripts/release.sh, scripts/beta-signing.sh, scripts/beta_publish.py, scripts/release-version.sh]
---

# 59. Morse builds signed opt-in betas from main

**Context.** Testers want each merge while other users and Homebrew need a stable
download. The GitHub environment in ADR 0048 lets a hosted Mac sign with the team and
Sparkle key that existing installations trust.

**Decision.** A release checks the stable feed by default. Turning on **Get beta
updates** stores a local preference and switches the same daily and manual checks to
`https://raw.githubusercontent.com/minor-inventions/morse-releases/main/beta/appcast.xml`.
GitHub sees the feed path, IP address and Sparkle User-Agent. Morse sends no profile or
speech and adds no logs. The beta channel requires opt-in. Both feeds and DMGs must
verify with the same EdDSA key. Developer builds still have no feed.

The hosted Mac checks out the exact main commit with read access and builds unsigned.
Only the signing step receives the six signing and notarization secrets. It uses a
temporary keychain, checks the team and Sparkle public key, submits the app and DMG
to Apple, staples the tickets and verifies Gatekeeper and both update signatures.
Manual runs stop after verification. Publishing is off by default. Once enabled,
only a push to main can give the publishing step the releases token. It creates a
GitHub prerelease before updating the beta feed, with a check against stale writers.
Stable releases remain manual.

**Consequences.** Each enabled merge uses hosted Mac minutes. The runner and the code
on main must be trusted, including build tools that run before signing. The workflow
keeps no artifacts or caches. The beta DMG uses a plain Applications shortcut so it
needs no Finder access. The commit count determines update order. A stable build
from the same commit sorts after its beta. Turning betas off waits for the next
newer stable build. A stable release also needs to refresh the beta feed when newer.
