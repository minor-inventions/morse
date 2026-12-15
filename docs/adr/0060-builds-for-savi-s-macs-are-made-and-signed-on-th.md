---
status: proposed
date: 2026-12-14
deciders: [coordinator, Savi]
area: [release, process]
supersedes: []
extends: [0015]
related: [0048, 0059]
code: [scripts/on-host.sh, scripts/host-lib.sh, scripts/check-host-run.sh, scripts/install-app.sh, scripts/live-test-run.sh, justfile, docs/check-host.md]
---

# 60. Builds for Savi's Macs are made and signed on the check host

**Context.** Builds and app tests took over the Mac mini, where Savi works and dictates
all day. With a check host set up (his MacBook, `docs/check-host.md`), `just install`,
`run`, `snapshots` and `live-test` can build there instead. Two signing questions came
with that. First, the MacBook signs with its own Apple Development certificate (SHA-1
9f7e…), which is a different certificate from the mini's (82c8…), with the same name and
team. Second, on the host nothing gives the live-test driver Accessibility: on the mini it
inherits it from the terminal, but on the host it runs under a launchd job, where macOS
holds `just` responsible for it.

**Decision.** `just install` builds Release once on the host and installs that same app
on both Macs, so the mini's /Applications Morse is signed with the host's certificate.
macOS matches Microphone and Accessibility grants on the designated requirement:
`identifier "fyi.savi.morse"`, Apple's anchor, and the leaf certificate's name
`Apple Development: Swinderpal Singh (XXESEBW449)`. Both certificates meet it. Measured
on December 14: after installing the MacBook's build, the mini's Morse logged
"microphone allowed, accessibility allowed" with no new grant. Morse now logs that line at
every launch, so a signing change that loses grants shows up in `just logs`.

On the host, `.build/live-test` is signed with the host's Apple Development identity as
`fyi.savi.morse.live-test` and runs as its own launchd job in the login session, so macOS
asks Accessibility of it. Savi grants it once on the host. The grant outlasts rebuilds,
because the requirement stays the same.

Release builds that leave Savi's Macs don't change: Developer ID from the release keychain
(ADR 0015) or the beta runner (ADR 0048, 0059).

**Consequences.** The mini doesn't build what it runs. Both Macs run the same binary,
which `just install` checks by hash. If either certificate is renewed under a different
name (a new Apple ID, another team), the requirement stops matching and grants are lost:
check `codesign -d -r-` on both Macs first, as the run-morse skill says. `--here` builds and
signs on the mini, as before.
