---
status: accepted
date: 2026-12-07
deciders: [Savi]
area: [network, release, dependencies]
related: [0003]
code: [App/Updates.swift, Packages/MorseKit/Sources/MorseCore/UpdateFeed.swift, scripts/release.sh, project.yml]
---

# 10. Morse checks for updates once a day

Date: 2026-12-07. Status: accepted.

**Context.** Week 3 hands Morse to about ten people. When a build has a bug we need the fix to
reach them without asking each one to download a DMG again. That means Morse asks a server
whether there's a newer version: a new kind of network call. The other two are model downloads
and cleanup (ADR 3).

We looked at three open-source dictation apps. VoiceInk (Swift, like us) uses Sparkle 2 with
an EdDSA key, the feed on GitHub Pages and the DMGs on GitHub Releases, and checks every 4
hours. Handy (Tauri) puts a signed `latest.json` on GitHub Releases. OpenWhispr (Electron) uses
`electron-updater` against GitHub Releases. Sparkle is the usual answer for a native Mac app
and needs no server of our own.

**Decision.** Morse uses Sparkle 2. Only builds made by `just release` can update; everyday
builds (`just run`, `just install`) have no feed address, never check, and don't show the menu
item.

What a check sends: one https GET for the feed,
`https://github.com/saviii/morse-releases/releases/latest/download/appcast.xml`, which GitHub
redirects to its file host. The request carries Sparkle's default User-Agent (`Morse/0.3.0
Sparkle/2.10.1`) and, like any request, your IP address. Nothing else: no query string, no
device id, no macOS version or hardware (Sparkle's system profile is off,
`SUEnableSystemProfiling = false`), nothing you said, no settings. GitHub's logs are the only
place a check is recorded; we run no server and see no list of who checked.

How often: automatically about once every 24 hours while Morse runs
(`SUScheduledCheckInterval = 86400`), and whenever you click "Check for Updates…" in the
popover. If there's a newer version, Sparkle shows a window and you choose; nothing downloads
until you click Install (`SUAutomaticallyUpdate = false`). The download is the DMG from the
same GitHub release.

Trust: the feed and the DMG are each signed with an EdDSA key whose private half lives only in
Savi's Keychain. Morse carries the public half and refuses a feed or DMG that doesn't verify
(`SURequireSignedFeed`, `SUVerifyUpdateBeforeExtraction`), so someone who took over the GitHub
repo still couldn't push an update. `just release` signs every build with the same Developer ID
team and bundle id, and refuses to finish otherwise; macOS ties the Microphone and
Accessibility grants to those, so they survive updates.

Where it lives: a separate public repo, `saviii/morse-releases`, holding only releases. The
code repo is private until week 4, so testers couldn't reach its Releases, and the feed address
is built into every copy we hand out, so it should outlive the launch. A public repo costs
nothing, needs no new account, and its "latest" links give the landing page a fixed download
address (`.../releases/latest/download/Morse.dmg`). The other options: GitHub Pages or savi.fyi
for the feed adds a site deploy to every release, and S3 or R2 adds an account, a bill and keys.

Turning it off: `defaults write fyi.savi.morse SUEnableAutomaticChecks -bool false` stops the
daily check; the menu item still works when you click it. There's no switch in the app until
someone asks for one (minimal UI).

**Consequences.** GitHub sees a request from each copy of Morse about once a day. Changing the
feed address later needs one release that still lives at the old address and points at the
new one. Losing the EdDSA private key means testers can't update and must download the next
version by hand, so Savi keeps a backup (docs/RELEASING.md). Anything more sent with a check,
or a check to anywhere else, needs a new ADR.
