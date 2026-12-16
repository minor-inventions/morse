---
name: release
description: Publish a Morse stable release - pick a tested beta, write the notes and run just stable, which publishes that exact beta DMG on GitHub. Only when someone types /release.
disable-model-invocation: true
---

# Release

Wraps `docs/RELEASING.md`. Read it first; this skill is the order of steps, not a copy.
Everything runs on GitHub: there is no keychain, password or Mac step. Publishing is public
and every installed Morse picks it up within a day, so publish only the version you were
asked for.

Argument: the beta to release, e.g. `/release 0.4.0-beta.264`. If none was given, propose the
newest beta on the version in `project.yml`
(`gh release list --repo minor-inventions/morse-releases -L 5`) and say which one.

## 1. Before publishing

- The beta is on `MARKETING_VERSION` in `project.yml`, and no `v<version>` tag exists yet
  (`git tag -l 'v*'`).
- The `qa` skill's checklist has run on the beta's commit (`docs/qa/compat-matrix.md`): no
  new ❌ in paste or password handling.
- If a Mac can take over its keyboard for six minutes, score it: `just scoreboard --live
  --cleanup --version <version>` on the beta's commit. If it says **OVER BUDGET**, stop and
  say which number, by how much, against the last release's row. Add the rows in a small
  PR (`Scoreboard: <version>`).

## 2. Notes

Write a notes file outside the repo: one `- ` line per change a user would notice, plain
words, from the PRs merged since the last stable tag (one commit per PR on `main`):

```bash
git log --format=%s v<last>..<beta's commit>
```

`gh pr view <N>` has the "What changes for you" section to write from. Leave out research,
docs and tooling PRs. Run the lines through `write-like-a-person` if you have it.

## 3. Publish

```bash
just stable <beta> <notes file>
```

It prints the run's URL. Wait for it (`gh run watch <id> --repo minor-inventions/morse`).
The run checks the DMG's notarization, Gatekeeper, update signature and the app inside
before publishing anything; if it fails, read its log, fix the cause in a PR, and run it
again.

Then check:

- `gh release list --repo minor-inventions/morse-releases -L 1` shows `Morse <version>` as
  Latest, and `git fetch --tags && git tag -l v<version>` shows the tag.
- `gh release download v<version> --repo minor-inventions/morse-releases -p appcast.xml -O -`
  has the version, the notes and the right download URL.

## 4. After

Open a PR raising `MARKETING_VERSION` in `project.yml` so the next betas build toward it,
and report the release URL and the scoreboard row.
