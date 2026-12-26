# Building the app on another Mac

`just run`, `just snapshots`, `just live-test` and `just install` build and drive the app.
On the Mac you're working at, a build takes the whole machine for minutes. If you have a
second Mac, they can run there instead: the **check host** (the name is older than this
use; checks themselves run on GitHub).

The host is this Mac's own setting, never committed: `MORSE_CHECK_HOST` in the environment,
else `~/.config/morse/check.env`, which `just check-host-setup` writes. With no host they run
here; if the host doesn't answer, they run here and say so in one line. Nothing goes anywhere
but your own Mac, over SSH.

## Setting one up

On the check host (once):

1. System Settings → General → Sharing → Remote Login: on, for your user only.
2. The same Xcode as this Mac, opened once, its Metal toolchain
   (`xcodebuild -downloadComponent MetalToolchain`), and `brew install just xcodegen`.
3. An Apple Development certificate for team `7V37E9XS66`: Xcode → Settings → Accounts →
   the team → Manage Certificates. To sign with your own team, put the same
   `~/.config/morse/signing.xcconfig` on both Macs ([development.md](development.md)).

On the Mac you work at (once):

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519
```

```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub you@Your-MacBook.local
```

`ssh-keygen` only if you don't have a key yet. `ssh-copy-id` asks for your password on the
host once. `you` is your user name on the host, if it differs from this Mac's. The host's
name is in System Settings → General → Sharing on it, under Local hostname. Then:

```bash
just check-host-setup you@Your-MacBook.local
```

It checks the host over SSH: git, the same Xcode as this Mac and its Metal toolchain,
`just`, XcodeGen, the signing identity, that `codesign` works the way the build signs, a
repository it can push to, GitHub, and disk space. It also copies this Mac's Swift package
downloads there (~3 GB, once), so the first build doesn't clone MLX from GitHub.
For anything missing it prints what to do on the host. When everything passes it saves the
host in `~/.config/morse/check.env` on this Mac (never in the repo). `just check-host-setup
off` stops using it.

The first build on the host starts from scratch; later ones are incremental.

## The app: run, snapshots, live test, install

`just run`, `just snapshots`, `just live-test` and `just install` go to the check host
(`scripts/on-host.sh`), one at a time, with the working tree as it is here. On the host they
run in `~/morse-check/worktree` (`scripts/check-host-run.sh`), which is kept so builds stay
incremental, in your login session there (see Signing):

- `run` builds Debug and opens Morse Dev on the host, in your login session there.
- `snapshots <folder>` takes them on the host and copies the files back into `<folder>`.
  `MORSE_SNAPSHOT_*` settings in the environment go along; one naming a folder outside the
  checkout keeps the snapshots here.
- `live-test` runs on the host, only when installed Morse is closed there. `--json <file>` is
  copied back to `<file>`.
- `install` builds Release once, on the host, installs it there, then copies the same app
  here and installs it (quit, swap, open; each Mac under its own app lock). It prints the
  binary's hash on each Mac and fails if they differ. If the host doesn't answer, it says it
  skipped it and builds and installs here only; if the host's own install fails, this Mac
  still gets the build, and it says the host didn't.

`--here` runs any of them on this Mac, as before; so does having no check host. If the host
doesn't answer, they run here and say so.

An app built on the host is signed with the host's Apple Development certificate. It's a
different certificate from this Mac's, but with the same name and team, and macOS matches
Microphone and Accessibility grants on those (`codesign -d -r-` shows the requirement), so
the grants here carry over. Both Macs get it as `/Applications/Morse Dev.app` (ADR 0088). Standalone Morse Dev logs its grants at launch: `just logs`, "launch:
microphone allowed, accessibility allowed".

### Live test

A helper keeps the original clipboard in memory and puts it back when the runner exits,
even if the runner is killed. On an interrupted run the helper quits the test build
before restoring, so it cannot paste over the original later. A newer copy or installed Morse dictation takes precedence. Only the test
placeholder and live Dev pastes carry the marker that allows restoration. The test stops
before replacing an unreadable or concealed item. To exercise recovery on a private
pasteboard without opening Morse, run this on a Mac.

```sh
mkdir -p .build
swiftc scripts/live-test/Clipboard.swift scripts/test-live-clipboard/main.swift -o .build/test-live-clipboard
.build/test-live-clipboard
```

Here the live test gets Accessibility from your terminal. On the host there is none, so
`.build/live-test` is signed (as `fyi.savi.morse.live-test`) and runs as its own launchd
job, and macOS asks Accessibility of it. The first run on the host stops with "This needs
Accessibility", before it presses anything. Once, on the host (not this Mac, whose Settings
look the same): System Settings → Privacy & Security → Accessibility, turn on `live-test`
and `Morse Dev`. If `live-test` isn't in the list, click +; in the file dialog type `~` (or press
⌘⇧G), paste `~/morse-check/worktree/.build/live-test` and choose it. `.build` is hidden, so
browsing to it needs ⌘⇧. first. The grant matches the driver's signature, not its build,
so it outlasts rebuilds.

The script presses Left ⌥, so Morse on the host needs that as its dictation key (Settings →
Shortcuts). With any other key it stops and says so.

`live-test-release` and `just scoreboard --live` stay on this Mac, so the scoreboard's
numbers keep coming from one machine.

## Signing

The build signs with the Apple Development key in the host's login keychain. An SSH session
can't use that keychain: `codesign` there fails with `errSecInternalComponent` (measured on
Savi's MacBook, December 2026), and `security` says "User interaction is not allowed". So
the build doesn't run in the SSH session. `scripts/check-host-run.sh` starts it as a
short-lived launchd job in your login session on the host (`launchctl bootstrap gui/<uid>`),
where the keychain is open, and streams its output back. Nothing about the keychain
changes, and no password goes anywhere.

That needs you logged in on the host. (Measured with the host's screen unlocked; macOS
keeps the login keychain open while the screen is locked unless you've set it to lock.) At
the login window after a restart, the recipe falls back to this Mac and says why. It never
skips signing.

If the setup's signing test times out, macOS is probably asking on the host whether
`codesign` may use the key. Click "Always Allow" there once.

A recipe also falls back to this Mac when the host's Xcode differs from this one's, so both
Macs run what the same Xcode built. Xcode updates itself, so expect this after an update
until the other Mac has it too.
