# Releasing Morse

`just release 0.3.0` turns the commit you're on into `.build/release/0.3.0/Morse.dmg` and
`appcast.xml`: signed with Developer ID, notarized by Apple, stapled, and with an update feed
signed by Morse's own key. It uploads nothing. Publishing is the two commands it prints at the
end.

Copies installed from that DMG check for updates about once a day and offer the next release
(what a check sends: `docs/adr/0010-update-checks.md`). Builds from `just run` and
`just install` never check.

Control requires Cua Driver. The install and archive recipes prepare version 0.76.1 in the worktree.
The first run needs access to the pinned GitHub release and its notices.
The Xcode build phase copies the verified helper and notices. The archive and
the copy used for signing must match the vendor's hashes and signature.
The signing step then signs the helper with the app's identity, records its
new digest in the app and checks the team and hardened runtime. Run
`just prepare-cua` and `just test-control-package` to check the vendor copy
and both build configurations without accessing signing keys.

## One-time setup (Savi)

These steps set up signing on the release Mac. None of them go in chat, in a
file in the repo, or to an agent. `just release` checks all of these first and tells you which
are missing. Steps 1 and 3 put their keys in the login keychain; the next section moves them
into the release keychain, which is where `just release` looks.

**1. A Developer ID Application certificate.** This needs the paid Apple Developer Program on
team `7V37E9XS66`, and only the account holder can make one. In Xcode: Settings → Accounts →
your Apple ID → the team → Manage Certificates… → `+` → Developer ID Application. Check it
worked:

```bash
security find-identity -v -p codesigning
```

If Xcode says only the Account Holder can do this (it did for us, even on an individual
membership), use the website: Keychain Access → Certificate Assistant → Request a Certificate
From a Certificate Authority, saved to disk; then developer.apple.com → Certificates → `+` →
Developer ID Application, upload that file, download the certificate and double-click it.

You should see a line with `Developer ID Application: … (7V37E9XS66)`. Back it up: in
Keychain Access, right-click the certificate → Export, save the `.p12` in your password
manager, delete the file. Lose it and you can make a new one; updates keep working as long as
it's the same team.

**2. A notary profile.** Apple checks every release for malware before Gatekeeper lets it
open. `notarytool` needs to sign in as you. Make an app-specific password at
[account.apple.com](https://account.apple.com) → Sign-In and Security → App-Specific Passwords
(call it "Morse notary"), then:

```bash
xcrun notarytool store-credentials morse-notary --apple-id YOUR_APPLE_ID_EMAIL --team-id 7V37E9XS66
```

It asks for the app-specific password and keeps it in your Keychain under `morse-notary`.

**3. The update key.** Morse only installs updates signed with this key. Build once so
Sparkle's tools are downloaded, then make the key:

```bash
just build
```

```bash
.build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
```

The private key goes into your login Keychain. It prints the public key: put it in
`project.yml` as `MORSE_UPDATE_PUBLIC_KEY` (replacing the placeholder) and merge that. The
public key is safe to share; an agent can make that edit.

Back up the private key. If it's lost, nobody can update to a new version and everyone has to
download one by hand.

```bash
.build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/Desktop/morse-update-key
```

Put that file's contents in your password manager, then delete the file
(`rm -P ~/Desktop/morse-update-key`).

**4. The releases repo.** Testers can't see `minor-inventions/morse` while it's private, so
downloads and the feed live in a public repo of their own, `minor-inventions/morse-releases`.
It already exists. It was made as `saviii/morse-releases` and moved to the org on
2026-12-11 (ADR 0047).

Every copy of Morse has its address built in, so don't rename or delete it. Copies from 0.3.6
and earlier have the old `saviii/` address built in and reach the feed through GitHub's
redirect, so never make a new repo called `saviii/morse-releases`: it would take over the
redirect.

## The release keychain

The Developer ID identity and the update key are enough to ship an update every copy of
Morse installs. In the login keychain they're open whenever you're logged in, to every
agent session on this Mac. So they live in a keychain of their own,
`~/Library/Keychains/morse-release.keychain-db`, that locks after 5 minutes idle and when
the Mac sleeps. `just release` asks for its password once and locks it again when it ends,
however it ends. Why, and what's still open: `docs/adr/0015-release-keychain.md`.

You run every step here yourself, in Terminal, in `~/morse`. No agent creates, moves,
exports or deletes these keys, and none ever sees the password.

```bash
scripts/release-keychain.sh status
```

shows which keychain holds each key, reading names only. `verify` says whether the move is
finished.

### Moving the keys

Do it all in one sitting, about 15 minutes, with your password manager open and no release
running. Check the password manager already holds both backups from steps 1 and 3 (the
Developer ID `.p12` and the update key); if one's missing, save the file you export below
into it before deleting the file.

1. Make the keychain. Pick a new password, not your Mac's, and save it in the password
   manager as "Morse release keychain". You type it twice:

   ```bash
   scripts/release-keychain.sh create
   ```

2. Export the Developer ID identity. Keychain Access → login → My Certificates →
   "Developer ID Application: … (7V37E9XS66)" → right-click → Export… → save as
   `~/Desktop/morse-devid.p12` (Personal Information Exchange). Give the file a password;
   it's only for the next step. macOS asks for your login password to allow the export.

3. Import it into the release keychain, letting `codesign` use it. macOS asks for the
   `.p12`'s password and the release keychain's:

   ```bash
   security import ~/Desktop/morse-devid.p12 -k ~/Library/Keychains/morse-release.keychain-db -T /usr/bin/codesign
   ```

4. Remove it from the login keychain. Keychain Access → login → My Certificates → the
   Developer ID certificate → click its arrow so the private key shows → select the
   certificate and the key → Delete. Only that one: leave "Apple Development" alone, it
   signs everyday builds.

5. Delete the file:

   ```bash
   rm ~/Desktop/morse-devid.p12
   ```

6. Export the update key (`just build` first if the folder is missing). macOS asks to let
   `generate_keys` read it: type your login password and click Allow, not Always Allow:

   ```bash
   .build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/Desktop/morse-update-key
   ```

7. Import it into the release keychain. Sparkle's tool saves into whichever keychain is the
   default, so this makes the release keychain the default for one command and puts login
   back right after, even if the import fails:

   ```bash
   security default-keychain -s ~/Library/Keychains/morse-release.keychain-db && .build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -f ~/Desktop/morse-update-key; security default-keychain -s ~/Library/Keychains/login.keychain-db
   ```

   It prints a public key. It must be the same as `MORSE_UPDATE_PUBLIC_KEY` in
   `project.yml`. If it isn't, stop and ask. If it says you already have a conflicting key,
   do step 8 first, then this step again; the file from step 6 still holds the key.

8. Remove it from the login keychain. This deletes only the login copy and prints the
   item's name, not the key:

   ```bash
   security delete-generic-password -s https://sparkle-project.org -a ed25519 ~/Library/Keychains/login.keychain-db
   ```

9. Delete the file:

   ```bash
   rm ~/Desktop/morse-update-key
   ```

10. Check, within 5 minutes of step 7 so the keychain is still open and its contents can be
    read. Every line should be ✓:

    ```bash
    scripts/release-keychain.sh verify
    ```

11. Lock it:

    ```bash
    security lock-keychain ~/Library/Keychains/morse-release.keychain-db
    ```

Sparkle needs no new setting afterwards: `sign_update` and `generate_keys` look for the key
in every keychain on the search list, and `create` put the release keychain there. Since
the login copy is gone, the release keychain's is the only one they find.

The first release after the move asks a few more times: once each for `codesign`,
`generate_keys` and `sign_update` to use the keys. Type the release keychain's password and
click Always Allow. That's safe here because the keychain is locked the rest of the time,
and a locked keychain asks for its password whatever the app.

**The notary profile stays where it is.** It can send a build to Apple for notarization and
read past submissions. It can't sign anything, and a notarized build still needs both keys
above before any copy of Morse will install it. Moving it would add a prompt and protect
nothing about updates. Its app-specific password can also read your iCloud mail, contacts
and calendars, though; if that worries you, revoke it at account.apple.com and make a new
one with step 2.

## Copies of the keys in GitHub

The beta workflow runs on GitHub Actions, which can't type the release keychain's
password. So copies of the keys live as secrets in the `beta-release` environment of
`minor-inventions/morse`, which only jobs on `main` can use, and `main` takes changes only
through pull requests. Why, and what a leak would cost: `docs/adr/0048-copies-of-the-release-keys-live-in-a-github-envi.md`.

You do all of this yourself, on the Mac mini, in Terminal, in `~/morse`. Nothing is pasted
into chat; the commands send each value straight to GitHub. No agent runs these.

1. Check `gh` is logged in as you, and that the release keychain holds exactly one signing
   identity, the Developer ID one (it asks for the keychain's password):

   ```bash
   gh auth status
   security unlock-keychain ~/Library/Keychains/morse-release.keychain-db
   security find-identity -v -p codesigning ~/Library/Keychains/morse-release.keychain-db
   ```

2. The Developer ID identity and the update key. macOS may ask whether `security` and
   `generate_keys` may export the keys: click Allow (not Always Allow). The `.p12`'s
   password is made up on the spot and never shown; both files are deleted at the end:

   ```bash
   d=$(mktemp -d); pw=$(openssl rand -base64 24)
   security export -k ~/Library/Keychains/morse-release.keychain-db -t identities -f pkcs12 -P "$pw" -o "$d/devid.p12"
   base64 -i "$d/devid.p12" | gh secret set DEVELOPER_ID_P12_BASE64 --env beta-release --repo minor-inventions/morse
   printf %s "$pw" | gh secret set DEVELOPER_ID_P12_PASSWORD --env beta-release --repo minor-inventions/morse
   .build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x "$d/sparkle"
   gh secret set SPARKLE_EDDSA_PRIVATE_KEY --env beta-release --repo minor-inventions/morse < "$d/sparkle"
   rm -rf "$d"; unset pw d
   security lock-keychain ~/Library/Keychains/morse-release.keychain-db
   ```

   If `generate_keys` is missing, run `just build` once first.

3. An App Store Connect API key, for notarization. In App Store Connect → Users and Access
   → Integrations → App Store Connect API → Team Keys, add a key named "Morse beta
   notarization" with the **Developer** role. Download the `.p8` (Apple lets you download it
   only once), and note the Key ID beside it and the Issuer ID above the list. Then, with
   the real file name:

   ```bash
   gh secret set APPLE_API_KEY_P8 --env beta-release --repo minor-inventions/morse < ~/Downloads/AuthKey_XXXXXXXXXX.p8
   gh secret set APPLE_API_KEY_ID --env beta-release --repo minor-inventions/morse
   gh secret set APPLE_API_ISSUER_ID --env beta-release --repo minor-inventions/morse
   ```

   The last two ask you to paste the value. Save the `.p8` in your password manager, then
   delete it from Downloads.

4. A token that can publish to `morse-releases`. On github.com → Settings → Developer
   settings → Fine-grained tokens → Generate new token: resource owner `minor-inventions`,
   expiration 90 days, only `morse-releases`, Repository permissions → Contents: Read and
   write. If the org asks to approve it, approve it under the org's Settings → Personal access
   tokens. Then paste it when this asks:

   ```bash
   gh secret set RELEASES_TOKEN --env beta-release --repo minor-inventions/morse
   ```

   Put its expiry date in your calendar: beta publishing stops when it runs out.

5. Check all seven names are there (this shows names and dates, never values):

   ```bash
   gh secret list --env beta-release --repo minor-inventions/morse
   ```

**If any of these leak**: revoke the API key in App Store Connect and the token on
github.com, then repeat steps 3 and 4. Talk to an agent before revoking the Developer ID
identity, and see ADR 0048 for the update key, which can't simply be swapped.

## Beta builds

Betas build on GitHub's hosted `xcode-27` runner, a standard runner that is free for public
repositories and a fresh machine for every job (ADR 0073). There is nothing to set up or
keep logged in. A run takes about 20 minutes and times out after 60.

**Which Xcode.** `scripts/ci-setup.sh` picks the newest release Xcode 27.x installed on the
image, at least 27.1, and the run's first step prints it. GitHub adds new minor Xcodes to the
image about a week after Apple ships them (the image's README lists what's installed), so a
beta can be built with an older 27.x than your Mac runs. Nothing needs changing when the
image catches up. A new major Xcode means a new image label in both workflows.

No workflow may use a self-hosted runner: the repository is public, and a fork's pull
request could add a workflow that asks for one. `scripts/guards.sh` fails any that does.

**Betas build only when asked** (ADR 0068). `just beta` starts the **Morse beta** workflow
on `main` and prints the run's URL; Actions → Morse beta → **Run workflow** on `main` does
the same. Merges build nothing by themselves. The run signs, submits the app and disk image
to Apple for notarization, checks the stapled tickets, Gatekeeper, the update key, the feed
signature and the download signature, and then publishes. Asking is publishing: there is
no run that signs without publishing, and no switch to turn on first.

For a local rehearsal without publishing, `scripts/test-beta.sh` checks the publish rules offline.
`just release 0.4.0-beta.1 --dry-run` builds the plain beta disk image with
a development signature and a throwaway update key. Neither needs the release keychain.
Local production signing still requires the keychain setup above. A login keychain
alone will fail that check even if `scripts/test-beta.sh` passes.

Only a requested run on `main` can publish. The workflow names each prerelease
`0.4.0-beta.N`, where N is the full commit count. Update the version prefix in
`.github/workflows/beta.yml` when starting the next series. The public DMG and signed
appcast go to a prerelease on `minor-inventions/morse-releases`. Once uploaded,
the signed appcast replaces `beta/appcast.xml` on that repository's main branch.
A stale job refuses to overwrite a newer feed. If the feed write fails after upload,
check the existing prerelease and restore its original signed appcast only if newer.
Never replace a published DMG with a rebuild.

**Trying the first beta.** Install the first prerelease DMG manually or wait for a
stable build containing the setting. Turn on **Get beta updates** in **Settings → Updates**.
Turning it off resumes stable checks. Sparkle never downgrades an installed build.
Make sure the beta feed exists before distributing a stable build with the setting.

## Each stable release

1. Be on `main`, up to date, with nothing uncommitted.
2. Pick the version. `0.3.0` for the first tester build, then `0.3.1` for fixes, `0.4.0` for
   a new feature. The build number is the count of commits on `main` followed by `.99` for stable or `.1` for beta. Sparkle
   compares that number, so never release from an older commit than the last release.
3. Score it. With nobody using the Mac for about six minutes (the live part presses keys
   and types into TextEdit), cleanup on in Settings, and no password field focused in any
   app ("Running it" in `docs/quality/scoreboard.md` says why):

   ```bash
   just scoreboard --live --cleanup --version 0.3.5
   ```

   It prints the release's speed and accuracy rows and fails, saying which number and by
   how much, if any is over its budget in `docs/quality/budgets.json`. Don't build a
   release that fails without deciding to on purpose. Add the rows to
   `docs/quality/scoreboard.md` in a small PR, and pull `main` again once it's merged.
4. Build it (about ten minutes, most of it waiting on Apple twice):

   ```bash
   just release 0.3.5
   ```

   It asks once for the release keychain's password: in Terminal if you ran it there, or in
   a macOS dialog if an agent started it. Type it only for a release you just started or
   said yes to. A password dialog for `morse-release` at any other time means something
   else is asking: click Cancel. The first time, macOS also asks whether Terminal may
   control Finder: allow that. Finder lays out the window
   people see when they open the DMG, and a Finder window opens and closes for a few seconds
   while it does. Eject any disk called Morse first.

   For release notes in the update window, write them in a file outside the repo, one
   `- ` line per change in plain words, and add `--notes`:

   ```bash
   just release 0.3.3 --notes ~/Desktop/notes.md
   ```

   The same file becomes the GitHub release's notes in the publish command it prints.
5. Try the DMG yourself: open it, drag Morse to Applications, open it. No Gatekeeper warning
   should appear.
6. Publish with the two commands it printed: a git tag on `minor-inventions/morse`, and a
   GitHub release on `minor-inventions/morse-releases` with `Morse.dmg` and `appcast.xml`. Copies already out there see
   it within a day, or right away with "Check for Updates…".

7. If the new stable build is newer than the beta feed, copy its signed `appcast.xml`
   unchanged to `beta/appcast.xml` on `minor-inventions/morse-releases` too. Compare
   the numeric components of `sparkle:version` first. Use the GitHub contents API with
   the blob SHA you just read. On a conflict, read the feed and compare again before
   retrying so a concurrent beta cannot be overwritten.

The download link for the landing page and for testers never changes:
`https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg`
(the old `saviii/` link redirects to it)

## Trying it without the keys

```bash
just release 0.3.0 --dry-run
```

Same build, signature checks, DMG and signed feed, but signed with the Apple Development
certificate and a throwaway update key, and not notarized. It never touches the release
keychain and works without one. Use it to check a change to the
release script. Don't hand that DMG to anyone: Gatekeeper will block it on other Macs.

## When something fails

- **A beta run fails in "Pick the newest Xcode 27.x"**: the image has no release Xcode 27.1
  or later. The step lists what it has. Wait for GitHub's next image, or look for a new
  label in [actions/runner-images](https://github.com/actions/runner-images).
- **A beta run fails building but `just check` passes on your Mac**: the image's Xcode is
  older than yours and the code uses something newer. Check the Xcode the run printed.

- **"Not ready to release"**: the list says which setup step is missing.
- **"There's no release keychain" or "isn't in the keychain search list"**: "Moving the
  keys", step 1. `create` only adds it to the list if it already exists.
- **"A release key is still outside the release keychain"**: run
  `scripts/release-keychain.sh verify`; it names the keychain and the key.
- **"The release keychain is still locked"**: the password was cancelled or mistyped.
  Nothing was built; run it again.
- **The release was killed and the keychain may be open**: lock it with
  `security lock-keychain ~/Library/Keychains/morse-release.keychain-db`. It would lock by
  itself within 30 minutes idle or on sleep anyway, but its timer stays at 30 minutes until
  the next release finishes; `scripts/release-keychain.sh verify`, run while it's unlocked,
  shows the timer.
- **An everyday build asks for the `morse-release` password**: click Cancel; everyday
  builds sign with Apple Development from the login keychain and don't need it. Tell an
  agent, since that means something is searching the release keychain when it shouldn't.
- **xcodebuild says a package isn't in Package.resolved**: the build uses exactly the
  committed pins and never updates a dependency by itself. Bump dependencies in their own PR
  (`just resolve`), then release from `main`.
- **Apple didn't accept it**: the script prints Apple's log. Usually a piece of code without
  the hardened runtime or a timestamp; the signature check before upload should catch those.
- **"Finder couldn't lay out the DMG window"**: Terminal isn't allowed to control Finder.
  Turn it on in System Settings → Privacy & Security → Automation → Terminal → Finder.
  To change how the window looks, edit `scripts/brand.swift` and run `just brand`; the
  window's size and icon spots in `scripts/release.sh` must match it.
- **Testers lost Microphone or Accessibility after an update**: the update was signed by a
  different team, or not with Developer ID. Check with
  `codesign -dvv /Applications/Morse.app` (look for `TeamIdentifier=7V37E9XS66`).
- **Your own Mac**: switching from a `just install` build to a release build means macOS asks
  for Microphone and Accessibility once more, because the signature changed. After that,
  updates keep them.

## Not done yet

- Keeping the `gh` login that can publish to `morse-releases` away from agent sessions.
  The release keychain covers the signing keys only (`docs/security/threat-model.md`,
  brief 1).
- Moving the feed again. If it ever has to leave `minor-inventions/morse-releases`, publish
  one last release there whose build points at the new address.
