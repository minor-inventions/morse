---
name: release
description: Cut a Morse release for testers - signed, notarized DMG and update feed with just release, then publish to minor-inventions/morse-releases. Only when Savi types /release.
disable-model-invocation: true
---

# Release

Wraps `docs/RELEASING.md`. Read it first; this skill is the order of steps and the stops,
not a copy. The publish step is public and every installed Morse picks it up within a day,
so **never publish without Savi's yes in chat for this version.**

Argument: the version, e.g. `/release 0.3.5`. If none was given, propose one from the last
tag (`git tag --sort=-v:refname | head -1`): patch for fixes, minor for a new feature.

## 1. Before building

- On `main` in the main checkout (not a worktree branch), up to date, clean:
  `git fetch origin && git status` shows nothing to commit and not behind. Never release
  from a commit older than the last release: Sparkle compares the build number, which is
  the commit count on `main` followed by `.99` for stable and `.1` for beta.
- `just check` passes on that commit.
- The `qa` skill's checklist has run on that commit (`docs/qa/compat-matrix.md`): no new
  ❌ in paste or password handling.
- If `scripts/release.sh`, `project.yml` or the DMG layout changed since the last tag
  (`git diff v<last>..HEAD --stat -- scripts/ project.yml`), run a dry run first. It needs
  no Developer ID or keys:

  ```bash
  just release <version> --dry-run
  ```

  Never hand out the dry-run DMG.

## 2. Scoreboard

Every release gets a row in `docs/quality/scoreboard.md`. `--live` takes over the keyboard
for about six minutes, so ask Savi to step away from the Mac first:

```bash
just scoreboard --live --cleanup --version <version>
```

Before he steps away, Savi makes sure no password field has focus in any app (the live test
stops at once if secure input is on) and that cleanup is on in Settings. If macOS asks
whether Morse may use the cleanup key, he chooses Always Allow. Never look for the key
yourself.

It prints a speed row and an accuracy row and checks them against
`docs/quality/budgets.json`. If it says **OVER BUDGET**, stop: show Savi which number, by
how much, and the last release's row, and don't build until he decides (fix first, or ship
and say so in the notes). If it passes, add both rows to the scoreboard in a small PR
(`Scoreboard: <version>`). Once it's merged, pull `main` again and build from there: the
row names the commit it measured, and a docs-only commit after it changes nothing it
measured. A budget changes only in its own PR that says why.

## 3. Notes

Write `~/Desktop/morse-<version>-notes.md`, outside the repo: one `- ` line per change a
tester would notice, plain words, from the PRs merged since the last tag (one commit per
PR on `main`, with its number):

```bash
git log --format=%s v<last>..HEAD
```

`gh pr view <N>` has the "What changes for you" section to write from.

Leave out research, docs and tooling PRs. Run the lines through `write-like-a-person` if you have it.
Show Savi the notes before building.

## 4. Build

```bash
just release <version> --notes ~/Desktop/morse-<version>-notes.md
```

About ten minutes, mostly waiting on Apple. Run it in the background. It stops early with
"Not ready to release" and a list if a setup step is missing (release keychain, certificate,
notary profile, update key): those are Savi's. Don't try to create or move them; point him
at the step in `docs/RELEASING.md`. Eject any disk called Morse first.

**Expect one password prompt.** The signing keys are in the release keychain (ADR 0015),
locked except while a release runs. Before you start the build, tell Savi in chat: "macOS
is about to ask for the morse-release keychain password for <version>." The script then
puts up macOS's dialog and waits; he types it. If it fails with "still locked", he
cancelled or mistyped: ask, then run it again. The script locks the keychain when it ends,
pass or fail. The first release after the move also asks him once each for `codesign`,
`generate_keys` and `sign_update` (Always Allow), and macOS may ask whether Terminal may
control Finder (Allow).

**Never** unlock, export or read the release keychain yourself: no `security
unlock-keychain`, `security export`, `find-generic-password -w`, `generate_keys -x`, no
typing into its dialog with computer use, and no asking Savi for the password. Only
`scripts/release-keychain.sh status` and `verify`, which read names only. If a dialog for
it shows up when no release is running, tell Savi to click Cancel.

## 5. Check what came out

The script already staples both and runs Gatekeeper on the app and the DMG; it fails
loudly if either is rejected. On top of that:

- `spctl --assess -vv --type open --context context:primary-signature .build/release/<version>/Morse.dmg`
  says Notarized Developer ID (paste the line in your report).
- Mount it: the app's `CFBundleShortVersionString` is `<version>` and
  `codesign -dvv` shows `TeamIdentifier=7V37E9XS66`.
- `appcast.xml` has the version, the notes and the right download URL.

Then Savi opens the DMG himself, drags Morse to Applications and opens it: no Gatekeeper
warning, the window laid out as in #63.

## 6. Publish (only after Savi says yes)

The script printed two commands. Run them as printed:

```bash
git tag v<version> <commit> && git push origin v<version>
```

```bash
gh release create v<version> --repo minor-inventions/morse-releases --title "Morse <version>" --notes-file <notes> <dmg> <appcast>
```

Check `gh release list --repo minor-inventions/morse-releases -L 1` shows it as Latest. The download
link never changes:
`https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg`.

After stable publication, follow step 7 of “Each stable release” in `docs/RELEASING.md`
to offer that same signed update to beta subscribers if it is newer.

## When it fails

`docs/RELEASING.md` "When something fails" covers notarization, Finder layout and lost
permissions. A script bug is a normal PR on a branch (#56, #60, #63 and #68 were all
found on release day); prove the fix with `--dry-run`, or a real run with
`MORSE_RELEASE_ANY_BRANCH=1` that you don't publish.
