# The beta runner

Betas build on a Mac of ours, not on GitHub's Macs, so they cost no Actions minutes
([ADR 0067](adr/0067-betas-build-on-savi-s-own-macs-as-self-hosted-ru.md)). The Mac runs
GitHub's runner program, which takes the **Morse beta** job
(`.github/workflows/beta.yml`) whenever `main` changes. Registering a runner needs an
admin of `minor-inventions/morse`, so Savi does the steps below. Agents don't.

## The runner Macs

| Mac | Owner | Runner name | Since |
|---|---|---|---|
| Savis-MacBook-Pro-2.local (M1 Pro) | Savi | `savis-macbook` | 2026-12 |

A runner Mac holds the signing keys while a beta builds. Whoever controls it then could
sign an update every copy of Morse would install. So: FileVault on, it stays with its
owner, and it runs no other runner.

## What the Mac needs

The same things as the check host (`docs/check-host.md`, "Setting one up"), minus the
signing certificate, because the job brings its own keys:

- Xcode 27.3 (27C47), opened once. The job stops at its first step on any other Xcode.
  To move to a new Xcode, change `MORSE_XCODE` in `beta.yml` in the same week you
  update the runner Macs.
- The Metal toolchain: `xcodebuild -downloadComponent MetalToolchain`.
- Homebrew and XcodeGen: `brew install xcodegen`. The job installs nothing.
- `gh` and `python3` (Xcode's is fine).
- You logged in. codesign needs your login session, so the runner runs as a launchd
  agent in it. After a restart, nothing builds until you log in.
- Awake on power: System Settings → Battery → Options → "Prevent automatic sleeping on
  power adapter when the display is off". A closed laptop delays betas; it doesn't lose
  them.

## Registering the runner (Savi, once)

1. On github.com: **minor-inventions/morse → Settings → Actions → Runners → New
   self-hosted runner**. Pick **macOS** and **ARM64**. Keep the page open: it shows a
   registration token that works for an hour.

2. On the MacBook, in Terminal, make the runner's own folder. It must not be inside
   `~/morse-check` (the check host's) or any checkout:

   ```bash
   mkdir ~/actions-runner-morse && cd ~/actions-runner-morse
   ```

   Then paste the page's **Download** commands (the `curl`, the checksum check and the
   `tar`). They carry the current version and its checksum.

3. Configure it, with the token from the page in place of `TOKEN`:

   ```bash
   ./config.sh --url https://github.com/minor-inventions/morse --token TOKEN --name savis-macbook --labels morse-beta --work _work --unattended
   ```

   GitHub adds `self-hosted`, `macOS` and `ARM64` itself. `morse-beta` is the label the job
   asks for.

4. Install and start it as a launchd agent in your login session:

   ```bash
   ./svc.sh install
   ```

   ```bash
   ./svc.sh start
   ```

   `./svc.sh status` shows it running. Back on the Runners page, `savis-macbook` shows
   **Idle**.

If the Runners page has no **New self-hosted runner** button, the organization blocks
repository runners: **minor-inventions → Settings → Actions → Runners** (or **Runner
groups**) and allow them for `morse`.

## Getting the first beta

Any push to `main` starts the job, and it waits up to 24 hours for a runner. Once the
runner is idle:

- If the PR that moved betas here was merged in the last day, its run is already waiting
  and starts by itself.
- Otherwise: **Actions → Morse beta**, open the newest run from a push to `main`, and
  **Re-run all jobs**. Use a push run: **Run workflow** (manual) signs and notarizes but
  never publishes.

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

## A known gap

This Mac is also the `just check` host, where agents run branch code as `savi`. For the
few minutes a beta signs, its keys sit in a temp folder that user can read. ADR 0067
names the gap and the fix: run the runner as its own macOS user, kept logged in in the
background. Until Savi decides, the steps below use his own user.

## What the job leaves on the Mac

Only the runner's checkout of the repository, in `~/actions-runner-morse/_work`. The job
builds at background priority and keeps the Mac awake while it does. Its first and last
steps run `scripts/beta-runner-clean.sh`, even after a failure or a cancel: it deletes
the temporary keychain (should `release.sh` not have), its temp folder, and the build
(`.build`, the generated project). It never touches the release keychain or your login
keychain's contents. Don't run a local `just release` while a beta is signing. A beta and a `just check` on the same Mac don't share folders; the
check goes first.

## Stopping or removing it

Pause betas without unregistering:

```bash
cd ~/actions-runner-morse && ./svc.sh stop
```

`./svc.sh start` resumes. While it's stopped, only the newest push waits in the queue
(earlier ones are dropped, and their changes come with it), for up to 24 hours. After
that, the next merge builds a beta again.

Remove it for good: on the Runners page, open the runner, **Remove**, and copy the
removal token it shows. Then:

```bash
cd ~/actions-runner-morse && ./svc.sh stop && ./svc.sh uninstall
```

```bash
./config.sh remove --token TOKEN
```

Then delete `~/actions-runner-morse`. If the Mac is lost or might be compromised, remove
the runner on the Runners page first (that works without the Mac), then follow ADR 0048's
steps for leaked keys.

## Adding a second Mac

For Savi's partner, or anyone else. Not done yet.

1. **Savi agrees** and adds the Mac to the table at the top of this file in a PR. Its
   owner needs merge rights on `minor-inventions/morse` and accepts what a runner Mac
   means (above): FileVault on, kept with them, no other runners on it.
2. The owner gets the Mac ready: "What the Mac needs" above, the same Xcode build.
3. Savi opens **Settings → Actions → Runners → New self-hosted runner** and sends the
   registration token to the owner privately. It expires in an hour and registers one
   runner.
4. The owner follows "Registering the runner" steps 2 to 4 on their Mac, with their own
   `--name` (say `partner-macbook`) and the same `--labels morse-beta`.
5. Each job goes to whichever runner Mac is idle. To check the new one, stop the other
   for a while (`./svc.sh stop`), re-run a push run, and check it published as above.

Removing a Mac is "Stopping or removing it", plus its row out of the table.
