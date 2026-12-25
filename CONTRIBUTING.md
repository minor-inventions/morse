# Contributing

Morse is early. Issues are the best way to help right now: what you said, what Morse typed,
and which app you were in. If it's about speed, say which Mac and which speech model.

Before proposing a feature, check [SCOPE.md](SCOPE.md) for what's being built now, and
[.out-of-scope/](.out-of-scope/README.md) for ideas we've already said no to, each with the
reason.

## Working on the code

You need macOS 15 or later on Apple Silicon, Xcode 27.1 or later, and
`brew install xcodegen just`. Then:

```bash
just run
```

Push your branch and open a pull request: GitHub runs the checks on it
(`.github/workflows/checks.yml`). Ready PRs from branches in this repository targeting
`main` default to auto-merge. Keep work in draft until it can ship. A maintainer queues
fork and Dependabot PRs. Resolve every review thread after addressing it, including Greptile
findings. The merge queue tests the combined changes before merging. Unless you have write
access, each run waits until a maintainer approves it. `just test` runs the unit tests
locally in seconds; `just check --unsigned` runs everything CI runs.
The project signs with the maintainer's Apple Development team, so to run the app put
`DEVELOPMENT_TEAM = YOUR_TEAM_ID` in `~/.config/morse/signing.xcconfig`.
[docs/development.md](docs/development.md) has the rest of the setup and every recipe.

Commit with your GitHub `noreply` address so your personal email stays out of the public
history: `git config user.email "ID+USERNAME@users.noreply.github.com"` in your clone (your
address is under GitHub → Settings → Emails).

Read [AGENTS.md](AGENTS.md) before changing code: it has the judgment calls no check makes, and three
of them catch most first PRs:

- **Promises are checked.** [docs/guide.md](docs/guide.md) lists everything that leaves the
  Mac. A change that adds a network call updates that list in the same PR
  (`scripts/network-guard.sh` checks). The few decisions that are hard to reverse are in
  [docs/adr/](docs/adr/README.md).
- **Docs change with the code.** If your PR makes the README, the guide or a doc wrong, fix
  it in the same PR.
- **Speed is measured.** Don't make key release → paste slower without numbers in the PR.

Every other doc is listed in [docs/README.md](docs/README.md).

AI-written code is welcome. You're responsible for understanding what you submit, and the PR
should say which tool you used.

## Security

Please report vulnerabilities privately, not in an issue. See [SECURITY.md](SECURITY.md).
