# Releasing Morse

`just release 0.3.0` turns the commit you're on into `.build/release/0.3.0/Morse.dmg` and
`appcast.xml`: signed with Developer ID, notarized by Apple, stapled, and with an update feed
signed by Morse's own key. It uploads nothing. Publishing is the two commands it prints at the
end.

Copies installed from that DMG check for updates about once a day and offer the next release
(what a check sends: `docs/adr/0010-update-checks.md`). Builds from `just run` and
`just install` never check.

## One-time setup (Savi)

Each step leaves a secret in your Keychain and nowhere else. None of them go in chat, in a
file in the repo, or to an agent. `just release` checks all of these first and tells you which
are missing.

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

**4. The releases repo.** Testers can't see `saviii/morse` while it's private, so downloads
and the feed live in a public repo of their own:

```bash
gh repo create saviii/morse-releases --public --description "Morse downloads and update feed" --add-readme
```

Every copy of Morse has this address built in, so don't rename or delete it.

## Each release

1. Be on `main`, up to date, with nothing uncommitted.
2. Pick the version. `0.3.0` for the first tester build, then `0.3.1` for fixes, `0.4.0` for
   a new feature. The build number is the count of commits on `main`, set for you; Sparkle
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

   It may ask once for Keychain access to the update key: allow it. The first time, macOS
   also asks whether Terminal may control Finder: allow that too. Finder lays out the window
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
6. Publish with the two commands it printed: a git tag on `saviii/morse`, and a GitHub release
   on `saviii/morse-releases` with `Morse.dmg` and `appcast.xml`. Copies already out there see
   it within a day, or right away with "Check for Updates…".

The download link for the landing page and for testers never changes:
`https://github.com/saviii/morse-releases/releases/latest/download/Morse.dmg`

## Trying it without the keys

```bash
just release 0.3.0 --dry-run
```

Same build, signature checks, DMG and signed feed, but signed with the Apple Development
certificate and a throwaway update key, and not notarized. Use it to check a change to the
release script. Don't hand that DMG to anyone: Gatekeeper will block it on other Macs.

## When something fails

- **"Not ready to release"**: the list says which setup step is missing.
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

- Keeping the release keys away from agent sessions on the same Mac: a separate, locked
  keychain or macOS user. Brief 1 in `docs/security/threat-model.md`.
- Moving the feed. If it ever has to leave `saviii/morse-releases`, publish one last release
  there whose build points at the new address.
