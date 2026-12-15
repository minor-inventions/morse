# Contributing

Morse is early. Issues are the best way to help right now: what you said, what Morse typed,
and which app you were in.

To work on the code you need macOS 15 or later on Apple Silicon, Xcode 27.1 or later, and
`brew install xcodegen just`. Then:

```bash
just setup
just test
just run
```

`just setup` turns on a pre-push hook that runs `just check`, which must pass before a PR.
Without an Apple Development identity, run `just check --unsigned`. GitHub runs the same
unsigned check on every pull request (`.github/workflows/checks.yml`). Unless you have write
access, each run waits until a maintainer approves it. Read `AGENTS.md` for how the code is laid out and the
rules, and `SCOPE.md` for what we're building now. Every other doc is listed in `docs/README.md`.

AI-written code is welcome. You're responsible for understanding what you submit, and the PR
should say which tool you used.

Commit with your GitHub `noreply` address so your personal email stays out of the public
history: `git config user.email "ID+USERNAME@users.noreply.github.com"` in your clone (your
address is under GitHub → Settings → Emails).
