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

`just setup` turns on a pre-push hook that runs `just check`, which must pass before a PR.
There's no remote CI; the hook is the check. Read `AGENTS.md` for how the code is laid out and the
rules, and `SCOPE.md` for what we're building now. Every other doc is listed in `docs/README.md`.

AI-written code is welcome. You're responsible for understanding what you submit, and the PR
should say which tool you used.
