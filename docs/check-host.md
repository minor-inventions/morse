# Running checks on another Mac

`just check` runs a signed Debug build and every unit test. On the Mac you're working at,
that takes the whole machine for minutes, and the pre-push hook runs it on every push. If
you have a second Mac, it can run the checks instead: the **check host**.

## How it works

`just check` (and the pre-push hook, through it) runs `scripts/check-dispatch.sh`:

1. If this Mac has a check host, it asks whether the host is there (`ssh` with a 3-second
   timeout, no password prompts).
2. If it answers, the commit goes to `~/morse-check/repo.git` on the host with `git push`,
   along with this Mac's `origin/main`, so the guard scripts judge the commit against the
   same main they would here (`scripts/from-main.sh`). The pre-push hook sends each commit
   going up; a plain `just check` sends the working tree as it is, uncommitted changes
   included, as a throwaway commit that changes nothing here.
3. `scripts/check-host-run.sh` checks the commit out on the host in one worktree,
   `~/morse-check/worktree` (kept, so builds stay incremental; it is reset to exactly the
   commit first), runs `scripts/check.sh` there in your login session (see Signing) with
   the host kept awake, and streams the output back. The check's exit code is the
   command's exit code. One check runs at a time: a second one waits, printing
   `waiting for <worktree>'s check on <host>`, rather than sharing the worktree and its
   caches or slowing both down. A busy host is never a reason to check here instead.
4. If there's no check host, it doesn't answer, or it can't run the check (below), it runs
   on this Mac at background priority (`taskpolicy -b`), so the Mac stays usable. It says
   which in one line.

`just check --local` always runs on this Mac, also at background priority: no check makes
this Mac laggy, however many sessions check at once.

Ctrl-C here, or a dropped connection, stops the check on the host too, or takes it out of
the queue. A lock left by a check that was killed is noticed and taken over. Nothing goes
anywhere but your own Mac, over SSH.

A check host only runs checks. Betas build on GitHub's hosted runner, not on any Mac of
ours (ADR 0073), and GitHub runs the unsigned check on every pull request too
(`.github/workflows/checks.yml`). The check the pre-push hook runs is still this one:
signed, or unsigned in a clone set up with `just setup --unsigned` (ADR 0079).

## Setting one up

On the check host (once):

1. System Settings → General → Sharing → Remote Login: on, for your user only.
2. The same Xcode as this Mac, opened once, its Metal toolchain
   (`xcodebuild -downloadComponent MetalToolchain`), and `brew install just xcodegen`.
3. An Apple Development certificate for team `7V37E9XS66`: Xcode → Settings → Accounts →
   the team → Manage Certificates.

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
`just`, XcodeGen, the signing identity, that `codesign` works the way the check signs, a
repository it can push to, GitHub, and disk space. It also copies this Mac's Swift package
downloads there (~3 GB, once), so the first check doesn't clone MLX from GitHub.
For anything missing it prints what to do on the host. When everything passes it saves the
host in `~/.config/morse/check.env` on this Mac (never in the repo). `just check-host-setup
off` stops using it.

The first check on the host builds from scratch; later ones are incremental.

## The app: run, snapshots, live test, install

`just run`, `just snapshots`, `just live-test` and `just install` go to the check host too
(`scripts/on-host.sh`), in the same queue as checks, with the working tree as it is here:

- `run` builds Debug and opens Morse on the host, in your login session there.
- `snapshots <folder>` takes them on the host and copies the files back into `<folder>`.
  `MORSE_SNAPSHOT_*` settings in the environment go along; one naming a folder outside the
  checkout keeps the snapshots here.
- `live-test` runs on the host, taking over its keyboard, not this Mac's. `--json <file>` is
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
the grants here carry over. Morse logs what it has at every launch: `just logs`, "launch:
microphone allowed, accessibility allowed".

### Live test

Here the live test gets Accessibility from your terminal. On the host there is none, so
`.build/live-test` is signed (as `fyi.savi.morse.live-test`) and runs as its own launchd
job, and macOS asks Accessibility of it. The first run on the host stops with "This needs
Accessibility", before it presses anything. Once, on the host (not this Mac, whose Settings
look the same): System Settings → Privacy & Security → Accessibility, turn on `live-test`
and `Morse`. If `live-test` isn't in the list, click +; in the file dialog type `~` (or press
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
the check doesn't run in the SSH session. `scripts/check-host-run.sh` starts it as a
short-lived launchd job in your login session on the host (`launchctl bootstrap gui/<uid>`),
where the keychain is open, and streams its output back. Nothing about the keychain
changes, and no password goes anywhere.

That needs you logged in on the host. (Measured with the host's screen unlocked; macOS
keeps the login keychain open while the screen is locked unless you've set it to lock.) At
the login window after a restart, the check falls back to this Mac and says why. It never
skips signing.

If the setup's signing test times out, macOS is probably asking on the host whether
`codesign` may use the key. Click "Always Allow" there once.

The check also falls back to this Mac when the host's Xcode differs from this one's: a
different Swift can compile or format the same code differently, so a pass there wouldn't
mean a pass here. Xcode updates itself, so expect this after an update until the other Mac
has it too.

## Numbers

Measured December 2026: the Mac mini (M4 Pro, 10 performance and 4 efficiency cores) checking,
Savi's MacBook Pro (M1 Pro, 6 and 2) as the check host, both on Xcode 27.3.

| Where | Time | The mini's CPU time |
|---|---|---|
| Mini, full speed, after a one-line change to MorseCore | 32 s | several minutes (286 s for a 74 s run) |
| Mini, background priority, same change | 115 s (3.6× slower) | the same work, on cores nobody else wants |
| MacBook, warm | 42 s | 0.35 s |
| MacBook, first check (builds from scratch) | 242–249 s | 0.47 s |

Background priority keeps the mini usable, but a background check only gets the CPU that
other work leaves over, so on a busy mini it can take many minutes. On the check host it is
neither slow nor in the way.
