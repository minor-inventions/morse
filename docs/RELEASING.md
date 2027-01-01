# Releasing Morse

## Shared version, independent releases

`VERSION` sets the minimum product version. Each platform independently moves past its own
latest stable patch. Both count the full history of the source commit with
`git rev-list --count`. The same commit always has the same build number, even if one
platform has already moved to its next patch.

| Platform | Beta tag in morse-releases | Stable tag in both repos |
| --- | --- | --- |
| Mac | `v0.4.1-beta.695` | `v0.4.1` |
| Omarchy | `omarchy-v0.4.1-beta.695` | `omarchy-v0.4.1` |

These are examples. Only stable releases tag source in `minor-inventions/morse`, always at
the tested commit. Downloads live in `minor-inventions/morse-releases`. Never move a published
tag or replace its files. Only Mac stable can set GitHub Latest. Existing Sparkle and
Homebrew clients depend on it.

Each workflow runs independently. `scripts/release-paths.sh` selects inputs for both.
Changes to Core, Cleaner, starter dictionaries and VERSION affect both platforms.
Each compares against the beta its own users are offered, so a skipped build can catch up later.
Preview the generated sections with `scripts/release-notes.sh mac HEAD` or
`scripts/release-notes.sh omarchy HEAD`. A mixed commit appears once under Shared.
Explicit Mac stable notes override the generated text.

## Omarchy

Pull requests rehearse packaging and verification with a disposable key. No release is
published. For a live release, configure a GitHub environment called `omarchy-release`
restricted to main. Keep it separate from Apple's signing environment.

- Set the environment secret `RELEASES_TOKEN` with contents write access to
  `minor-inventions/morse-releases` only. Use a dedicated ASCII-armored OpenPGP signing
  key in `OMARCHY_SIGNING_KEY` suitable for unattended signing.
- Set environment variables `OMARCHY_PUBLIC_KEY` to the armored public key and
  `OMARCHY_FINGERPRINT` to its uppercase 40-character primary fingerprint. Publish
  the public key and fingerprint through a trusted channel before inviting testers.
- Run `just omarchy-beta` to publish the first beta from main. Set the repository variable
  `MORSE_AUTO_OMARCHY` to `enabled` for subsequent automatic betas. Other values pause them.
- After testing a beta, run e.g. `just omarchy-stable 0.4.1-beta.695`. It checks the
  original main commit and its CI result, verifies the signatures and signed manifest,
  and publishes the identical package and database. The stable job needs no private key.

Each versioned release contains a signed x86_64 Arch package, a signed `morse.db`
repository snapshot and a signed source manifest. Its download directory is a pinned
pacman repository. Verify the signatures before trusting assets.

Installed copies update through pacman, from two places in the releases repo:

- `omarchy/beta/morse.db` and `omarchy/stable/morse.db` on its main branch say which package
  each channel offers. They only move forward. GitHub can serve the previous one for about five minutes.
- The `omarchy-packages` release holds the newest 40 packages, and any a channel still offers.
  Files there are added and later removed, never replaced. It's a prerelease, so it can't become Latest.

Each publish adds the package there before it moves the channel. To hold a bad beta back, ship
a newer one: `omarchy update` doesn't downgrade, though `omarchy refresh pacman` can.
Packages are signed; these databases aren't, as with Arch's own.
`Omarchy/packaging/signing-key.asc` is the public key users trust. It must match the environment's.

The `omarchy-v` tags in the releases repo are the record of what's published, and the two databases of what's offered. If a run stops
partway, run it again: it finishes what's left, including the pacman channel and the source tag. For a different
package, build a new commit.

## Mac

GitHub runs both steps.

- Every merge to `main` that changes the app ships a beta (the merge queue checked it first): GitHub's
  hosted Mac builds it, signs it with Developer ID, notarizes it and publishes it. `just beta`
  ships one of `main` now.
- `just stable 0.4.0-beta.N` publishes that exact beta DMG, unchanged, as the stable release.
  What testers ran is byte for byte what everyone gets.

Installed copies check for updates about once a day (what a check sends: the privacy list
in `docs/guide.md`; why the feed can't move: ADR 0084). Builds from `just run` and `just install` never check: they are Morse Dev
(`fyi.savi.morse.dev`), and `release.sh` and `promote.sh` refuse to ship that name or id
(`scripts/release-identity.sh`, ADR 0088).

## Development previews

Run `just development` or choose **development** in the Morse beta workflow on
`main`. This publishes a public, signed and notarized prerelease of the current
`main` commit. Local changes and feature branches are excluded. The workflow
uses the same isolated signing job as Beta. Development has its own concurrency
group, version suffix `-development.N` and signed feed at `development/appcast.xml`.
Build N.2 sorts after Beta N.1 and before the next commit’s beta. Stable promotion
accepts only Beta. No push triggers Development.

Share the versioned prerelease link from the releases repository. On first install
choose **Settings → Updates → Development** to follow future previews. This is
the normal Morse app with the same local history and permissions. It replaces
an installed release. Local Morse Dev stays separate. A Development build from
the same commit as Beta contains the same features.

## Beta builds

Betas build on GitHub's hosted `xcode-27` runner, a standard runner that is free for public
repositories and a fresh machine for every job. There is nothing to set up or
keep logged in. One job builds the unsigned app, starting from the third-party packages'
Release build that an earlier beta cached for the same Xcode and package pins (a change to
either builds everything once), so only our own code compiles. It builds rather than
archives, because `xcodebuild archive` compiles everything again every time, and copies the
app and its dSYMs into the archive folder. Before upload, `scripts/beta-symbols.sh` checks
that the executable is stripped and its UUID matches the dSYM for each architecture.
A second job, on a fresh machine
with no cache, gets that app and the signing secrets, signs, notarizes and publishes
(`docs/security/threat-model.md`, section 10, says why they're apart).

**Which Xcode.** `scripts/ci-setup.sh` picks the newest release Xcode 27.x installed on the
image, at least 27.1, and the run's first step prints it. GitHub adds new minor Xcodes to the
image about a week after Apple ships them (the image's README lists what's installed), so a
beta can be built with an older 27.x than your Mac runs. Nothing needs changing when the
image catches up. A new major Xcode means a new image label in the workflows.

No workflow may use a self-hosted runner: the repository is public, and a fork's pull
request could add a workflow that asks for one. `scripts/guards.sh` fails any that does.

**Betas follow merges**. Every pull request merges through the merge queue, which runs the
**Checks** on exactly the commit that lands on `main`. That push starts the **Morse beta**
workflow. A quick Linux job fails, shipping nothing, if the queue's checks didn't pass on
that commit (`scripts/beta_publish.py checked`), and it skips (`scripts/beta-ship.sh`) when a later
commit on `main` also changes the app (that commit's beta ships it; `just beta` doesn't wait
for checks, and a stable release takes only a beta whose commit passed them), or when only docs,
research, skills, evals, `Tools/`, `iPhone/`, Markdown or the listed CI and development
harness files changed since the beta in
`beta/appcast.xml`. Otherwise the run signs, submits the app and disk image to Apple for
notarization, checks the stapled tickets, Gatekeeper, the update key, the feed signature and
the download signature, and then publishes. One builds at a time, and a newer one replaces
any still waiting.

`just beta` builds `main` now, whatever changed, and prints the run's URL; Actions → Morse
beta → **Run workflow** on `main` does the same. Automatic betas run only while the
repository variable `MORSE_AUTO_BETA` is `enabled` (Settings → Secrets and variables →
Actions → Variables); set it to `disabled` to pause them. Asking still works. Every run that
builds also publishes: there is no run that signs without publishing.

The workflow names each prerelease `<version>-beta.N`, where N is the full commit count.
Mac reads `VERSION`, the stable Mac tags and the stable Sparkle feed. The beta DMG
and signed appcast go to a prerelease on `minor-inventions/morse-releases`. Once uploaded,
the signed appcast replaces `beta/appcast.xml` on that repository's main branch.
A stale job refuses to overwrite a newer feed. If the feed write fails, leave the tag in
place and publish a newer build from a later commit.

Mac and Omarchy files upload to a draft, which goes public once GitHub has every one of them
(`upload` in `scripts/beta_publish.py`). If a run reports an unfinished draft, delete that
draft, never a published release, and run it again.

**Trying the first beta.** Install the first prerelease DMG manually or wait for a
stable build containing the setting. Pick **Beta** in **Settings → Updates**.
Picking **Stable** resumes stable checks; Sparkle never downgrades an installed build, so the
page says the beta stays until a newer stable release.

## Homebrew delivery

After publication, each workflow requests `update-morse.yml` on the
[Homebrew tap](https://github.com/minor-inventions/homebrew-tap). Configure
`HOMEBREW_DISPATCH_TOKEN` in the `homebrew-sync` environment restricted to the `main` branch. Use a fine-grained token
scoped to **only** `minor-inventions/homebrew-tap` with Actions read and write.
Keep the release publisher's token scoped to the releases repository.

The tap resolves both channels itself. The stable cask follows the latest stable
release and `morse@beta` follows the beta appcast. Check **Update Morse casks**
in the tap's Actions history to confirm delivery. If dispatch fails or the token
is absent, the publisher warns and the tap still runs daily. Retry the tap workflow
directly without republishing Morse.

## Each stable release

1. Pick the beta: one testers have been running. The newest is in
   `beta/appcast.xml` in `minor-inventions/morse-releases`; its release list also has
   Omarchy's `omarchy-v` betas, which this can't promote. Each version is released once,
   so pick the newest beta of the version you're releasing.
2. Score it (optional, any Mac). `just scoreboard --live --cleanup --version 0.4.0` on the
   beta's commit takes over the keyboard for about six minutes and fails if a number is
   over its budget in `docs/quality/budgets.json` ("Running it" in
   `docs/quality/scoreboard.md`). Add the rows to the scoreboard in a small PR.
3. Write the notes in a file, one `- ` line per change a user would notice, in plain words,
   starting from `scripts/release-notes.sh mac <beta's commit>`, which leaves out Omarchy-only
   changes. Keep its Shared and Mac headings; the update window shows them in order.
   Compare the notes and the beta with the [README](../README.md). Verify the install
   steps, shortcuts, examples, screenshots and privacy claims. Remove stale preview
   labels and retired features, and link to the guide for details.
4. Publish:

   ```bash
   just stable 0.4.0-beta.264 notes.md
   ```

   It starts the **Morse stable** workflow and prints its URL (a notes file it can't read
   stops it first). The run checks that the checks passed on the beta's commit, downloads it, checks the update signatures of its feed
   and DMG, notarization and Gatekeeper, and checks the app inside (bundle, version, build,
   update feed and key, oldest macOS, Developer ID, team). Then it writes a stable feed for the same
   DMG, signs it with the update key, publishes both as the latest release on
   `minor-inventions/morse-releases`, and tags the beta's commit `v0.4.0` here. Rerunning
   a run that already published changes nothing; it stops if that version is out as
   anything but these files.

The next betas take the next patch (`0.4.1`) by themselves. For a new feature release,
raise `VERSION` (`0.5.0`) in a PR.

The stable release keeps the beta's build number. Beta testers already have it, so Sparkle
offers them nothing, and the beta feed needs no change.

The download link for the landing page and for testers never changes:
`https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg`
(the old `saviii/` link redirects to it)

## Trying it without the keys

```bash
just release-dry-run 0.4.0-beta.1
```

The same build, signature checks, DMG and signed feed as a beta, signed with your Apple
Development certificate and a throwaway update key, and not notarized. Use it to check a
change to `scripts/release.sh`. Don't hand that DMG to anyone: Gatekeeper will block it on
other Macs. `scripts/test-beta.sh` checks the release scripts' guards and publish rules
offline, with no Mac.

## The keys

The keys live as secrets in the `beta-release` environment of `minor-inventions/morse`,
and nowhere else agents can reach. Only jobs on `main` can use it, and `main` takes changes
only through pull requests, so a merge to `main` is as sensitive as holding the keys: a PR
that changes a workflow using `beta-release` gets read for where the secrets go.

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD` | The Developer ID Application identity (team `7V37E9XS66`) as a `.p12`, and its password |
| `SPARKLE_EDDSA_PRIVATE_KEY` | The update key every installed copy trusts. Its public half is `MORSE_UPDATE_PUBLIC_KEY` in `project.yml` |
| `APPLE_API_KEY_P8`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` | An App Store Connect team API key with the Developer role, for notarization |
| `RELEASES_TOKEN` | A fine-grained token: owner `minor-inventions`, only `morse-releases`, Contents read and write, 90 days |

Agents never read, print or set them; they may list their names
(`gh secret list --env beta-release --repo minor-inventions/morse`). The account holder
keeps a backup of the `.p12` and the update key in a password manager. Lose the update key
and no installed copy can update again: everyone would have to download a new one by hand.

**Replacing one.** The account holder does it from the backup, with `gh` logged in as
themselves. Nothing is pasted into chat; each command sends the value straight to GitHub:

```bash
base64 -i devid.p12 | gh secret set DEVELOPER_ID_P12_BASE64 --env beta-release --repo minor-inventions/morse
gh secret set DEVELOPER_ID_P12_PASSWORD --env beta-release --repo minor-inventions/morse
gh secret set SPARKLE_EDDSA_PRIVATE_KEY --env beta-release --repo minor-inventions/morse < morse-update-key
gh secret set APPLE_API_KEY_P8 --env beta-release --repo minor-inventions/morse < AuthKey_XXXXXXXXXX.p8
gh secret set APPLE_API_KEY_ID --env beta-release --repo minor-inventions/morse
gh secret set APPLE_API_ISSUER_ID --env beta-release --repo minor-inventions/morse
gh secret set RELEASES_TOKEN --env beta-release --repo minor-inventions/morse
```

Those without `<` ask you to paste the value. Delete the files afterwards.

- **Developer ID**: only the account holder of team `7V37E9XS66` can make one, at
  developer.apple.com → Certificates → `+` → Developer ID Application. Updates keep working
  with a new one as long as it's the same team.
- **API key**: App Store Connect → Users and Access → Integrations → App Store Connect API →
  Team Keys, role **Developer**. Apple lets you download the `.p8` only once.
- **Token**: github.com → Settings → Developer settings → Fine-grained tokens, as in the
  table. If the org asks to approve it, approve it under the org's Settings → Personal
  access tokens. Beta and stable publishing stop when it expires, so note the date.

**If any of these leak**: revoke the API key in App Store Connect and the token on
github.com, then make new ones. Talk to an agent before revoking the Developer ID
identity. The update key can't simply be swapped (ADR 0084): only an update signed with
the old key can move installed copies to a new one.

## The releases repo

Downloads and the feed live in a public repo of their own,
`minor-inventions/morse-releases`. It was made as `saviii/morse-releases` and
moved to the org on 2026-12-11.

Every copy of Morse has its address built in, so don't rename or delete it. Copies from 0.3.6
and earlier have the old `saviii/` address built in and reach the feed through GitHub's
redirect, so never make a new repo called `saviii/morse-releases`: it would take over the
redirect.

## When something fails

- **A run fails in "Pick the newest Xcode 27.x"**: the image has no release Xcode 27.1 or
  later. The step lists what it has. Wait for GitHub's next image, or look for a new label
  in [actions/runner-images](https://github.com/actions/runner-images).
- **A beta fails building but `just check` passes on your Mac**: the image's Xcode is older
  than yours and the code uses something newer. Check the Xcode the run printed.
- **A beta fails with "Morse 0.4.0 is already out"**: a stable release of that version came
  out while it built. The next merge or `just beta` takes the next version by itself.
- **xcodebuild says a package isn't in Package.resolved**: the build uses exactly the
  committed pins and never updates a dependency by itself. Bump dependencies in their own PR
  (`just resolve`).
- **Apple didn't accept it**: the run prints Apple's log. Usually a piece of code without
  the hardened runtime or a timestamp; the signature check before upload should catch those.
- **"The checks never passed on …"**: that beta was built without passing checks (asked
  for while they failed, or replaced before they finished). Release a later beta whose commit
  passed them.
- **The stable run fails after publishing** (at the tag): run it again; it finds the release
  already out and only adds the tag.
- **Testers lost Microphone or Accessibility after an update**: the update was signed by a
  different team, or not with Developer ID. Check with
  `codesign -dvv /Applications/Morse.app` (look for `TeamIdentifier=7V37E9XS66`).
- **Your own Mac**: a `just install` build is Morse Dev, a separate app with its own
  switches, so installing a release beside it asks for Microphone and Accessibility once for
  Morse, and neither takes the other's. An old `/Applications/Morse.app` from `just install`
  before Morse Dev (signed Apple Development) still shares the id with releases: replace it
  with a download.

## Not done yet

- Moving the feed again. If it ever has to leave `minor-inventions/morse-releases`, publish
  one last release there whose build points at the new address.
