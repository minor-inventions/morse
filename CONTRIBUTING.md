# Contributing

Morse is early. Issues are the best way to help right now. For a dictation bug, reproduce
it with a made-up sentence and share the sentence, what Morse typed and the app you used.
Include your Morse version, macOS version, Mac model and speech model. Issues are public.
Keep private text, recordings and logs out of them.

Before proposing a feature, check [SCOPE.md](SCOPE.md) for what's being built now, and
[.out-of-scope/](.out-of-scope/README.md) for ideas we've already said no to, each with the
reason.

## Working on the code

You need macOS 15 or later on Apple Silicon and Xcode 27.1 or later. From the root
of your clone, install the build tools and run the unit tests. You can do this
without a signing identity.

```bash
brew install xcodegen just
xcodebuild -downloadComponent MetalToolchain
just test
```

To launch **Morse Dev**, set up an Apple Development signing identity and put
`DEVELOPMENT_TEAM = YOUR_TEAM_ID` in `~/.config/morse/signing.xcconfig` on the Mac
that builds the app. See the [build guide](docs/development.md#build-it) for details.

Start **Morse Dev** with its own settings, history and dictionary.

```bash
just run
```

To import settings, history, usage totals and words from the downloaded app, use
`just run --here MORSE_IMPORT_RELEASE=1` instead. Only do this with code you trust.
The [one-time import](docs/development.md#build-it) skips existing files, settings
and Keychain items. Previously imported data stays in Morse Dev.

## Opening a pull request

Push your branch and open a pull request. GitHub runs the checks on it
(`.github/workflows/checks.yml`). Ready PRs from branches in this repository targeting
`main` default to auto-merge. Keep work in draft until it can ship. A maintainer queues
fork and Dependabot PRs. Resolve every review thread after addressing it, including Greptile
findings. The merge queue tests the combined changes before merging. Unless you have write
access, each run waits until a maintainer approves it.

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
  it in the same PR. See [README review](#readme-review) below.
- **Speed is measured.** Don't make key release → paste slower without numbers in the PR.

Every other doc is listed in [docs/README.md](docs/README.md).

AI-written code is welcome. You're responsible for understanding what you submit, and the PR
should say which tool you used.

## README review

Read the [README](README.md) as someone installing Morse today. Try the examples,
check the screenshots and remove promises that no longer hold. Keep the first steps
and privacy choices there. Put detailed settings in the [guide](docs/guide.md).

For changes to the app, MorseKit, MorseShared, installation, releases or public docs,
the README workflow expects an update or a reason in the PR description. If the README
is still accurate, add a line like this and explain the actual change.

> README unchanged because this fixes a crash while loading the same speech model.

Editing the description reruns the review. Test-only changes need no explanation.
Run `python3 scripts/check_readme.py` from the repository root to check local links,
images, headings, the minimum macOS version, the download URL and `just` commands offline.

## Security

Please report vulnerabilities privately, not in an issue. See [SECURITY.md](SECURITY.md).
