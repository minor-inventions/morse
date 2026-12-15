---
name: run-morse
description: Build and launch the Morse app, read its logs, take screenshots, and sort out macOS permission problems. Use to see a change working in the real app, to gather PR evidence, or when mic or Accessibility permissions stop working.
---

# Run Morse

## Build and launch

```sh
just run
```

Builds the app and launches it: on the check host when this Mac has one and it answers
(`docs/check-host.md`), else here. To see it here, read its logs here or screenshot it,
use `just run --here`. On the host, `ssh <host> /usr/bin/log show …` reads its logs and
`just snapshots <folder>` brings PNGs back. Look for Morse’s face in the menu bar. The dot beside it
changes to sound bars while listening, three dots while working and `!` on a problem.
Hold ⌥Space and talk to trigger it.

To relaunch after a change, run `just run` again: it quits the old copy itself. Don't
`pkill -x Morse` or `open` the app by hand. `just run`, `install`, `snapshots` and
`live-test` share one lock per Mac (on the check host too, where they also queue behind
checks), so a session in another worktree waits instead of quitting your Morse mid-run
(`--no-wait` fails instead).

## Logs

```sh
just logs
```

Streams `/usr/bin/log stream --predicate 'subsystem == "fyi.savi.morse"'`. Always write
`/usr/bin/log`: in zsh, plain `log` is a shell built-in and silently does something else. Run it in the background
(or a second terminal) before triggering the thing you're checking, and read it after.
For something that already happened:

```sh
/usr/bin/log show --last 5m --predicate 'subsystem == "fyi.savi.morse"'
```

App code logs with `Logger(subsystem: "fyi.savi.morse", category: "<area>")`. Never log what
the user said or pasted.

## Screenshots

```sh
screencapture -x /tmp/morse-<what>.png          # whole screen, no shutter sound
screencapture -x -R x,y,w,h /tmp/morse-<what>.png  # just a region
```

Look at the image before using it as evidence. Crop out notifications, other apps and
anything private before it goes in a PR. For a recording: `screencapture -v` (Ctrl-C to
stop) and say how long it is.

## Permissions: check signing first

Morse needs Microphone and Accessibility (to paste). macOS ties those grants to the app's
code signature. Every build is signed with the same Apple Development identity, so the grants
survive rebuilds.

**If grants vanish after a build, check signing before anything else:**

```sh
codesign -dv --verbose=4 <path to Morse.app> 2>&1 | grep -E "Authority|TeamIdentifier|Identifier"
security find-identity -v -p codesigning
```

The Authority should be the Apple Development identity and the TeamIdentifier should match
earlier builds. If it says `adhoc`, or the team changed, that's the cause: fix the signing
settings, rebuild, relaunch. Don't reset permissions with `tccutil` or ask Savi to re-grant
until signing is confirmed right; re-granting an ad-hoc build just breaks again next build.

Granting permissions is Savi's job: System Settings > Privacy & Security > Microphone /
Accessibility. Tell him exactly which toggle; never script around the prompt.

## Can't see something?

If an agent can't check a behavior from logs and screenshots (it needs a real voice, or a
key held down), ask Savi to do it with short numbered steps and tell you what happened.
