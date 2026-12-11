# Contributing

Morse is early. Issues are the best way to help right now: what you said, what Morse typed,
and which app you were in.

To work on the code you need macOS 15 or later on Apple Silicon, Xcode, and
`brew install xcodegen just`. Then:

```bash
just setup
just test
just run
```

`just setup` turns on a pre-push hook that runs the signed `just check`, which must pass before
a PR. GitHub Actions also runs `just check --unsigned` on an Apple Silicon Mac for pull requests
to `main`. Read `AGENTS.md` for the layout and rules, and `SCOPE.md` for what's being built now.
Every other doc is listed in `docs/README.md`.

AI-written code is welcome. You're responsible for understanding what you submit, and the PR
should say which tool you used.
