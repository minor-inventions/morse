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
just setup
just run
```

`just setup` turns on a pre-push hook that runs `just check`, which must pass before a PR.
The project signs with the maintainer's Apple Development team, so set `DEVELOPMENT_TEAM` in
`project.yml` to your own, or run `just setup --unsigned` so the hook runs
`just check --unsigned`, a compile-only app build.
GitHub runs the same unsigned check on every pull request (`.github/workflows/checks.yml`).
Unless you have write access, each run waits until a maintainer approves it.
[docs/development.md](docs/development.md) has the rest of the setup and every recipe.

Commit with your GitHub `noreply` address so your personal email stays out of the public
history: `git config user.email "ID+USERNAME@users.noreply.github.com"` in your clone (your
address is under GitHub → Settings → Emails).

Read [AGENTS.md](AGENTS.md) before changing code. It has the layout and the rules, and three
of them catch most first PRs:

- **Decisions are binding.** Accepted records in [docs/adr/](docs/adr/README.md) say how
  things work. A change that contradicts one, or adds a network call, a dependency, a
  permission or a speech engine, needs a new record in the same PR.
- **Docs change with the code.** If your PR makes the README, the guide or a doc wrong, fix
  it in the same PR.
- **Speed is measured.** Don't make key release → paste slower without numbers in the PR.

Every other doc is listed in [docs/README.md](docs/README.md).

AI-written code is welcome. You're responsible for understanding what you submit, and the PR
should say which tool you used.

## Security

Please report vulnerabilities privately, not in an issue. See [SECURITY.md](SECURITY.md).
