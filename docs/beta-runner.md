# The beta runner

Betas build on a Mac of ours, not on GitHub's Macs, so they cost no Actions minutes
([ADR 0067](adr/0067-betas-build-on-savi-s-own-macs-as-self-hosted-ru.md)). The Mac runs
GitHub's runner program, which takes the **Morse beta** job
(`.github/workflows/beta.yml`) whenever `main` changes.

The runner runs as its own standard macOS user, `morsebeta`, kept logged in in the
background. Agents run branch code on the same Mac as `savi` (it's also the check host),
and a different user can't read the signing keys while a beta signs. `morsebeta` is for the
runner only: no agents, no check-host work, nothing else. Registering a runner needs an
admin of `minor-inventions/morse`, so Savi sets it up. Agents don't.

## The runner Macs

| Mac | Owner | Runner user | Runner name | Since |
|---|---|---|---|---|
| Savis-MacBook-Pro-2.local (M1 Pro) | Savi | `morsebeta` | `savis-macbook` | 2026-12 |

A runner Mac holds the signing keys while a beta builds. Whoever controls it then could sign
an update every copy of Morse would install. So: FileVault on, it stays with its owner, and
it runs no other runner.

## Setting it up

Once, on the runner Mac, in Terminal as `savi`, from a checkout of the repository:

```bash
just beta-runner-setup
```

It asks for `savi`'s Mac password (sudo), then for a password for the new user (pick a long
one and save it in your password manager; the script never sees it). It may ask a y/n
question about Xcode. Everything else it does by itself:

1. Makes `morsebeta`, a **Standard** user named Morse Beta, with a private home folder. If
   `morsebeta` exists as an administrator, it stops and says so.
2. Checks Xcode 27.3 (27C47) is the selected Xcode, belongs to root (offers the
   `chown` if not) and has run its first launch, and that the Metal toolchain is there.
   The toolchain is a big download, so if it's missing the script prints the command
   and leaves it to you.
3. Installs XcodeGen and `gh` into `morsebeta`'s own `~/bin`, as `morsebeta`, each a pinned
   version whose SHA-256 must match.
4. Downloads GitHub's runner into `~morsebeta/actions-runner-morse`, also pinned and
   checked.
5. Registers it as `savis-macbook` with the label `morse-beta`. The registration token comes
   from your own `gh` (which needs admin on the repository) and goes straight to
   `config.sh` on its input: never shown, never on a command line, never saved. If your
   `gh` can't make one, it says where to get one on GitHub and reads it hidden.
6. Installs the runner's launchd agent, which starts whenever `morsebeta` logs in, and
   stops the Mac sleeping on power (Battery → Options → "Prevent automatic sleeping on
   power adapter when the display is off"). A closed lid still sleeps: that delays betas,
   it doesn't lose them.

Then it prints the two things left, which only you can do:

1. **Log into Morse Beta.** Menu bar → Fast User Switching (your name, top right) →
   **Morse Beta**, and its password. Skip the Apple Account, Siri and the rest. The runner
   starts by itself. No Fast User Switching menu? System Settings → Control Center → Fast
   User Switching → Show in Menu Bar.
2. **Switch back** to `savi` the same way, **without logging out**. `morsebeta` stays
   logged in behind you, and the runner keeps running.

Running it again is safe: every step that's done is skipped. To see where things stand
without changing anything:

```bash
just beta-runner-setup --check
```

`--dry-run` prints what it would run, with no sudo and no downloads.

**The first beta.** Any push to `main` starts the job, and it waits up to 24 hours for a
runner. If the PR that moved betas here was merged in the last day, its run starts by
itself. Otherwise: **Actions → Morse beta**, the newest run from a push to `main`, **Re-run
all jobs**. Use a push run: **Run workflow** (manual) signs and notarizes but never
publishes. Then check it published (below).

If the repository's Runners page has no **New self-hosted runner** button and
registering fails, the organization blocks repository runners: **minor-inventions →
Settings → Actions → Runners** and allow them for `morse`, then run the script again.

The job's first step (`scripts/beta-runner-check.sh`) stops with the fix if any of this is
off: the runner running as `savi` or an administrator, no login session, a home folder
others can read, the wrong Xcode or one not owned by root, a tool missing or in a place
another user can change, or no Metal toolchain.

## After a restart

FileVault asks for a password at startup, and nothing builds until `morsebeta` is logged
in. `morsebeta` can't unlock FileVault (the script doesn't give it a secure token), so log
in as `savi` as usual, then menu bar → Fast User Switching → **Morse Beta**, enter
its password, and switch straight back to `savi`. The runner starts by itself when
`morsebeta` logs in. Pushes made while it was down wait in the queue (only the newest one;
see "Stopping or removing it").

## How to tell a beta published

- The run is green and its step **Publish only on opted-in main pushes** ran (a skipped
  step shows a grey icon: the run was manual, or `MORSE_AUTO_BETA` isn't `enabled`).
- The prerelease is there:

  ```bash
  gh release list --repo minor-inventions/morse-releases --limit 3
  ```

  The top line is `0.4.0-beta.N`, where N is the commit count of that `main` commit
  (`git rev-list --count origin/main`).
- The feed names it:

  ```bash
  curl -s https://raw.githubusercontent.com/minor-inventions/morse-releases/main/beta/appcast.xml | grep -m1 shortVersionString
  ```

- In Morse with **Get beta updates** on, **Check for Updates…** offers it.

## What the job leaves on the Mac

Only the runner's checkout of the repository, in `morsebeta`'s
`~/actions-runner-morse/_work`, and Xcode's and SwiftPM's caches in `morsebeta`'s home. The
job builds at background priority and keeps the Mac awake while it does. Its first and last
steps run `scripts/beta-runner-clean.sh`, even after a failure or a cancel: it deletes the
temporary keychain (should `release.sh` not have), its temp folder, and the build (`.build`,
the generated project). Nothing of `savi`'s is touched: not his keychains, not
`~/morse-check`. A beta and a `just check` on the same Mac don't share folders; the check
goes first.

## Updating Xcode or the tools

To move to a new Xcode, change `MORSE_XCODE` in `beta.yml` in the same week you update the
runner Macs, then run `just beta-runner-setup --check` on each (an Xcode from outside the
App Store needs the `chown`, which the script offers). For a new XcodeGen or `gh`, change
its version and SHA-256 at the top of `scripts/beta-runner-setup.sh` (the release page
lists each file's digest), merge, and run `just beta-runner-setup` again on each runner
Mac. The runner program updates itself.

## Stopping or removing it

Pause betas without unregistering, as `morsebeta`:

```bash
cd ~/actions-runner-morse && ./svc.sh stop
```

`./svc.sh start` resumes. While it's stopped, only the newest push waits in the queue
(earlier ones are dropped, and their changes come with it), for up to 24 hours. After that,
the next merge builds a beta again.

Remove it for good: on the Runners page, open the runner, **Remove**, and copy the removal
token it shows. Then, as `morsebeta`:

```bash
cd ~/actions-runner-morse && ./svc.sh stop && ./svc.sh uninstall
```

```bash
./config.sh remove --token TOKEN
```

Then, as `savi`, delete the `morsebeta` user in Users & Groups. If the Mac is lost or might
be compromised, remove the runner on the Runners page first (that works without the Mac),
then follow ADR 0048's steps for leaked keys.

## Setting it up by hand

What the script does, if you'd rather, or it fails somewhere. Top to bottom, once. Steps 1 and 3 are as `savi`; the rest are as `morsebeta`.

1. **Make the user** (as `savi`). System Settings → Users & Groups → **Add User**:
   - New User: **Standard** (not Administrator).
   - Full name `Morse Beta`, account name `morsebeta`.
   - A long password, saved in your password manager.

   Then System Settings → Control Center → **Fast User Switching**: Show in Menu Bar.
   While you're in System Settings: Battery → Options → "Prevent automatic sleeping on power
   adapter when the display is off". A closed laptop delays betas; it doesn't lose them.

2. **Log into it once.** Menu bar → the Fast User Switching icon → **Morse Beta**. Skip the
   Apple Account, Siri and the rest. Open Terminal and make its home folder private:

   ```bash
   chmod 700 ~
   ```

3. **Xcode and Metal, for every user** (switch back to `savi` for this step). Xcode 27.3
   (27C47) in `/Applications`, opened once, and the Metal toolchain:

   ```bash
   xcodebuild -downloadComponent MetalToolchain
   ```

   Xcode must belong to root, so no other user can change the tools a beta is built with.
   An App Store Xcode already does. Check:

   ```bash
   stat -f %Su /Applications/Xcode.app
   ```

   If that doesn't say `root`, fix it (asks for your password):

   ```bash
   sudo chown -R root:wheel /Applications/Xcode.app
   ```

4. **Its own tools** (as `morsebeta`, in Terminal). The job never uses Homebrew, which
   `savi` owns. XcodeGen and `gh` go in `morsebeta`'s own `~/bin`:

   ```bash
   mkdir -p ~/bin ~/tools && cd ~/tools
   ```

   ```bash
   curl -fLO https://github.com/yonaskolb/XcodeGen/releases/download/2.46.0/xcodegen.zip && unzip -q xcodegen.zip && ln -sf ~/tools/xcodegen/bin/xcodegen ~/bin/xcodegen
   ```

   ```bash
   curl -fLO https://github.com/cli/cli/releases/download/v2.103.3/gh_2.103.3_macOS_arm64.zip && unzip -q gh_2.103.3_macOS_arm64.zip && ln -sf ~/tools/gh_2.103.3_macOS_arm64/bin/gh ~/bin/gh
   ```

   Check all of it works as this user. Each should print a version:

   ```bash
   xcodebuild -version && xcrun -sdk macosx metal --version && ~/bin/xcodegen --version && ~/bin/gh --version
   ```

   Don't sign `gh` in to anything: the job brings its own token.

5. **Register the runner** (as `morsebeta`). In a browser, as either user:
   **minor-inventions/morse → Settings → Actions → Runners → New self-hosted runner**,
   **macOS**, **ARM64**. The page shows a registration token that works for an hour. In
   `morsebeta`'s Terminal:

   ```bash
   mkdir ~/actions-runner-morse && cd ~/actions-runner-morse
   ```

   Paste the page's **Download** commands (the `curl`, the checksum check and the `tar`).
   Then, with the page's token in place of `TOKEN`:

   ```bash
   ./config.sh --url https://github.com/minor-inventions/morse --token TOKEN --name savis-macbook --labels morse-beta --work _work --unattended
   ```

   GitHub adds `self-hosted`, `macOS` and `ARM64` itself. `morse-beta` is the label the job
   asks for. If the page has no **New self-hosted runner** button, the organization blocks
   repository runners: **minor-inventions → Settings → Actions → Runners** and allow them
   for `morse`.

6. **Start it** (as `morsebeta`), as a launchd agent in this user's session:

   ```bash
   ./svc.sh install && ./svc.sh start
   ```

   `./svc.sh status` says it's running, and the Runners page shows `savis-macbook` as
   **Idle**.

7. **Switch back to `savi` without logging out.** Menu bar → Fast User Switching → your
   name. `morsebeta` stays logged in behind you, and the runner keeps running. Logging out
   of `morsebeta` stops it.

8. **Get the first beta.** Any push to `main` starts the job, and it waits up to 24 hours
   for a runner. If the PR that moved betas here was merged in the last day, its run starts
   by itself. Otherwise: **Actions → Morse beta**, the newest run from a push to `main`,
   **Re-run all jobs**. Use a push run: **Run workflow** (manual) signs and notarizes but
   never publishes. Then check it published (above).

## Adding a second Mac

For Savi's partner, or anyone else. Not done yet.

1. **Savi agrees** and adds the Mac to the table at the top of this file in a PR. Its owner
   needs merge rights on `minor-inventions/morse` and accepts what a runner Mac means
   (above): FileVault on, kept with them, no other runners on it.
2. The owner runs `just beta-runner-setup --name partner-macbook` (their own runner name)
   on their own Mac, from their own admin account in place of `savi`. Their runner user is
   also a standard user called `morsebeta`, used for nothing else.
3. Their `gh` isn't an admin of the repository, so the script asks for a registration
   token. Savi opens the New self-hosted runner page and sends the token to the owner
   privately; they paste it (it stays hidden). It expires in an hour and registers one
   runner. Then the same two steps: log into Morse Beta, switch back.
4. Each job goes to whichever runner Mac is idle. To check the new one, stop the other for a
   while (`./svc.sh stop`), re-run a push run, and check it published as above.

Removing a Mac is "Stopping or removing it", plus its row out of the table.
