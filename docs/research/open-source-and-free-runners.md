# Going open source to build on GitHub's free Macs

Checked 2026-12-15. Question: if `minor-inventions/morse` goes public, can betas (and checks)
run on GitHub's free hosted Macs instead of Savi's MacBook (ADR 0067, 0068) or paid minutes?

**Short answer: yes, and it has already worked once.** GitHub's `xcode-27` runner is a
standard runner, free and unlimited for public repositories. Morse built, signed, notarized
and published a beta on it on 2026-12-15 with Xcode 27.1, in 19 minutes (run
[49459305282](https://github.com/minor-inventions/morse/actions/runs/49459305282)). Every
later run failed only on billing: "The job was not started because recent account payments
have failed or your spending limit needs to be increased" (run
[49479431651](https://github.com/minor-inventions/morse/actions/runs/49479431651)). The
`xcode-27` label was never a paid larger runner. It cost money because the repo is private.

Xcode 27.3 (27C47) isn't on the image yet, but it was merged into the image's recipe on
2026-12-14 and should deploy within about a week. Nothing in the code needs 27.3: it appears
only in `beta.yml`'s `MORSE_XCODE`, `scripts/beta-runner-check.sh` and the runner and
check-host docs, as the Xcode the MacBooks happen to have.

The work to go public is mostly repo hygiene and three settings that are safe while private
and unsafe once public (the self-hosted runner, repo-level secrets, and PR refs that can't be
deleted). No history rewrite is needed.

Raw notes with every quote: the research subagent's file in the side-session notes folder
(not in the repo).

## 1. Will the free runners build Morse today?

### Images and Xcode versions

From [actions/runner-images](https://github.com/actions/runner-images) (README last changed
2026-11-27) and the per-image READMEs as of 2026-12-14:

| Label | CPU | OS | Xcode installed | Default |
|---|---|---|---|---|
| `xcode-27` | arm64 | macOS 27.0.1 | 27.0 (27A266a), 27.1 (27A9275), 27.2 (27B52) | 27.1 |
| `macos-26`, `macos-latest` | arm64 | macOS 26 | 26.0.1 to 26.6 | 26.6 (17F113) |
| `macos-26-intel` | Intel | macOS 26 | 26.x | |
| `macos-15` | arm64 | macOS 15 | 16.0 to 16.4, 26.0.1 to 26.3 | 16.4 |
| `macos-15-intel` | Intel | macOS 15 | | |

There is no `macos-27` label. GitHub changed how it names Mac images: the
[Xcode 27 GA changelog](https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/)
(2026-10-15) says "Each image supports one major Xcode version rather than targeting a
specific operating system version." So `xcode-27` is the Xcode 27 image. macOS 14 is retired;
macOS 15 retires 2027-11-29 (runner-images #15456). `macos-latest` moved to macOS 26 in
mid-2026 (#14167).

Only `xcode-27` has an Xcode 27. The others top out at 26.6, which can't build Morse's
Xcode 27 project and SDK uses.

### When 27.3 arrives

- [PR #15519](https://github.com/actions/runner-images/pull/15519), merged 2026-12-14,
  adds `27.3+27C47` to `images/macos/toolsets/toolset-xcode-27.json`. 27C47 is the build
  Apple shipped on 2026-12-14, the same one the MacBooks run.
- It isn't deployed. The last `xcode-27-arm64` image release is 20261123.0387 (2026-11-24),
  and image update PR #15369 has been open since 2026-11-19, which is slower than the usual
  weekly cadence. Nobody has said why.
- The README's policy: one major Xcode per image, "all minor versions of the supported major
  version will be available", betas and RCs "as-is". Images usually update weekly and take
  2 to 3 days to roll out. GitHub gives no deadline for adding a new Xcode.
- Track record: Xcode 27.0 and 27.2 reached a live image about 6 to 7 days after Apple
  shipped them; 27.1 was there as an RC before Apple's final release. The Xcode 27 image was
  in preview from 2026-07-16 and GA on 2026-10-15.

My estimate is 27.3 on `xcode-27` around the week of 2026-12-21, give or take the stalled
update. The default will stay 27.1, so the workflow has to select 27.3 by path
(`sudo xcode-select -s /Applications/Xcode_27.3.app`, or `DEVELOPER_DIR`).

### Cost and limits

- [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners):
  "Use of the standard GitHub-hosted runners is free and unlimited on public repositories."
  `xcode-27` is in the standard list (arm64 M1, 3 CPU, 7 GB RAM).
- [Runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing):
  "Larger runners are not free for public repositories." That covers `xcode-27-xlarge` and
  every `-large`/`-xlarge` label ($0.077 or $0.102 a minute).
- [Limits](https://docs.github.com/en/actions/reference/limits): at most 5 macOS jobs at
  once on Free, Pro and Team plans; 6 hours a job.

## 2. Getting there

### (a) Build with the newest Xcode a free image has: works now

27.1 already built a signed beta of `main` as of #185. Since then #186 to #195 landed
(design, Control, the companion). I didn't build them with 27.1 or 27.2 here: installing a
second Xcode is a multi-gigabyte download that needs an Apple ID, which is Savi's, and the first
hosted run answers the question for free once the repo is public. The risk is low. 27.1 to
27.3 are minor SDK updates, and the package minimums (`platforms: [.macOS(.v15)]`, Swift
tools 6.0, FluidAudio, MLX 0.33.1, mlx-audio-swift 0.2.2, ONNX Runtime 1.24.2) don't move
with a minor Xcode. If something does use an API new in 27.2 or 27.3, the build fails
loudly, not silently.

What changes: `beta.yml` goes back to `runs-on: xcode-27` with the pre-#191 setup step
(`brew install xcodegen`, Metal toolchain download), selects the newest 27.x on the image,
and `MORSE_XCODE` follows it. Betas would then be built with a different minor Xcode than
the one developers check with, until 27.3 lands.

### (b) Install 27.3 at job time: no

- [setup-xcode](https://github.com/maxim-lobanov/setup-xcode) (v1.7.0) only switches between
  "pre-installed versions"; it downloads nothing.
- [xcodes](https://github.com/XcodesOrg/xcodes) (2.2.1) downloads only with an Apple ID
  (`XCODES_USERNAME`/`XCODES_PASSWORD`, plus two-factor). That means putting Savi's Apple ID
  in CI. I couldn't confirm that two-factor works headless.
- A cached `.xip` is out. Apple's Xcode and Apple SDKs Agreement (EA2002, 2026-06-08, §2.7)
  forbids you to "upload to or host on any website or server, sell, redistribute" Xcode, and
  an Actions cache or artifact on a public repo is exactly that.
- I found no measured time for downloading and expanding Xcode on a hosted runner. It would
  add to every 19-minute run, on a runner GitHub lists with 14 GB of disk.

### (c) Wait, with the MacBook as the stopgap: possible, not needed

Going public and waiting a week for 27.3 keeps betas exactly on 27.3, but the MacBook path
timed out on its first beta, and Savi doesn't want to pursue it. Option (a) covers the week.

### (d) Other options

- **Pin to `xcode-27` and let `MORSE_XCODE` say "27.x, at least 27.1"** in place of one exact
  build. Same as (a), written down as policy: betas use the newest 27.x the image has.
- **Stay private and pay** for hosted Mac minutes. Ruled out by Savi.
- **Another free CI** (Cirrus, Codemagic and similar). Their free Mac tiers are small and
  would need the signing secrets in a second place. Not worth it when GitHub's is free.

## 3. What going public takes

### Secrets in history

- A pattern scan of all commits on every local and remote ref, run locally with
  `git grep` (OpenAI, Anthropic, GitHub, AWS, Slack, Google, Groq key shapes, JWTs, PEM
  private keys), found nothing. The only key-like string is the test fixture
  `sk-fish-test-0123456789` in `FishAudioVoiceTests.swift`.
- No `.p12`, `.p8`, `.pem`, `.key`, `.env` or keychain file was ever committed.
- gitleaks 8.30.1 (Homebrew), run locally with `--redact` over every branch and all 163
  pull request heads (575 commits), found 2 hits, both one test fixture:
  rule `generic-api-key`, `Tools/speech-bench/CloudBench/Tests/CloudBenchTests/TranscriberTests.swift`
  line 7, commits 400e255 and 7250a85 (#117). It's the constant `secret`, documented as "a key
  that must never show up in anything the bench prints", a made-up value with `test` in it
  that the test checks stays out of the output. Not a real key. The `git grep` scan above
  agrees.

### Personal information

- **Commit metadata.** About 540 commits carry Savi's personal email or his Mac mini's
  `.local` host name as the author or committer address. Public commits show these. Options:
  accept it, or from now on commit with the GitHub `noreply` address. Rewriting old commits
  doesn't help (see "History rewrite" below).
- **Host name in files.** `docs/adr/0067-…` and `docs/beta-runner.md` name the MacBook's
  `.local` host name. Harmless, but easy to drop in the same PR that retires the runner.
- **Paths.** No real home folder appears anywhere in history; tests use `/Users/me`.
- **Recordings.** No audio files (`.wav`, `.m4a`, `.aiff`, `.caf`, `.mp3`) were ever
  committed. `just record-evals` keeps Savi's voice in Application Support, never in git.
  `evals/` holds only prompt text.
- **Notes.** `research/assistant/notes/` and `research/speech-landscape/notes/` are research
  write-ups. `CLAUDE.md` and two skills mention the portfolio and say "never mention job
  interviews"; tests use `savi-portfolio` as a folder name. All mild. Whether the
  job-interviews line should stay in a public `CLAUDE.md` is Savi's call.
- **`pr-assets` branch.** 249 images and films over 37 commits, used in PR bodies. The two I
  opened are offscreen snapshots with fixture data. Someone should skim the rest (especially
  `design-audit/`, `window-home/`, `pr-local-history/`) for real history or screen content.
- **Issues and PR bodies** become public too, with their comments and screenshots.

### Size, licence, dependencies

- Repo size 73 MB. The largest files are the two bundled models (8.7 MB and 7.4 MB) and the
  `pr-assets` images. Nothing needs Git LFS.
- `LICENSE` is MIT, "Copyright (c) 2026 Savi Singh".
- Swift packages: FluidAudio, swift-asn1, swift-collections, swift-crypto,
  swift-huggingface, swift-jinja, swift-numerics, swift-transformers (Apache-2.0);
  mlx-swift, mlx-audio-swift, onnxruntime-swift-package-manager, KeyboardShortcuts, yyjson
  (MIT); zstd (BSD); Sparkle and EventSource (MIT-style). All compatible with MIT.
- Bundled models: LiveKit's stock wake model (Apache-2.0, `LICENSE` and `NOTICE` next
  to it; removed with the wake word on 2026-12-16) and Smart Turn v3.2 (BSD-2-Clause, Daily),
  which ships its licence file.
- Downloaded at run time, not in the repo: Parakeet (CC-BY-4.0, attribution needed in the
  app's credits), Cohere Transcribe 2 Nano (Apache-2.0 per `cohere-transcribe.md`), Kokoro
  and Phonon voices (Apache-2.0), LocalVQE (Apache-2.0). Cua Driver is fetched by
  `scripts/cua.sh`, which pins its `LICENSE.md` by hash and ships it in the bundle. The
  openWakeWord models (CC BY-NC-SA) were only ever tried in research and never committed.

### The beta workflow in public

Checked with `gh api` on 2026-12-15:

- `beta.yml` triggers only on `workflow_dispatch`, runs only for
  `refs/heads/main` of `minor-inventions/morse`, uses `environment: beta-release`, and
  `release.sh` and `beta_publish.py` refuse anything else. Only people with write access can
  start a dispatch. Fine as is.
- The `beta-release` environment allows only the `main` branch (custom branch policy) but
  has no required reviewers, and admins can bypass it.
- **Secrets.** All seven (`APPLE_API_*`, `DEVELOPER_ID_P12_*`, `SPARKLE_EDDSA_PRIVATE_KEY`,
  `RELEASES_TOKEN`) are environment secrets in `beta-release`, and there are no repository
  secrets (`gh secret list --env beta-release`, checked again 2026-12-15). An earlier draft
  of this doc said they were repository secrets; that was wrong.
- **The self-hosted runner must go first.** The MacBook runner was registered with
  `[self-hosted, macOS, ARM64, morse-beta]`. GitHub's own advice is to use self-hosted runners
  only with private repositories, because a fork's pull request can add a workflow that asks
  for those labels. `scripts/guards.sh` would flag that workflow, but only after it ran.
  Deregister the runner (and remove `morsebeta`'s launchd agent) before visibility changes.
- **Fork PR approval.** Set Actions → "Require approval for all outside collaborators"
  so a first-time contributor's workflow waits for a maintainer.
- `RELEASES_TOKEN`: I can't see a secret's scope from here. Savi should confirm it's a
  fine-grained token limited to `minor-inventions/morse-releases`, Contents read and write,
  with an expiry.
- Default `GITHUB_TOKEN` permission is already `read`, and `beta.yml` sets
  `contents: read`. Actions allowed is "all"; consider "GitHub-created and pinned" since
  `beta.yml` already pins `actions/checkout` by SHA.
- `main` has a ruleset ("main: PRs only": no deletion, no force push, PRs required, 0
  approvals). Fine for now; worth requiring the PR check below once it exists.
- `minor-inventions/morse-releases` is already public.

### History rewrite

None needed: no secret was found, and the personal details found are ones Savi can choose to
leave. A rewrite wouldn't help much anyway. GitHub keeps 195 `refs/pull/*` refs that point
at the old commits and can't be deleted or rewritten from our side (only GitHub Support can
purge them), so anything in a PR's history becomes public regardless. If a real secret ever
turns up, the fix is to revoke it, not to rewrite.

### Bonus: checks on PRs

Once public, `just check --unsigned` could run on every PR on `xcode-27` for free (up to 5 at
a time). It can't run signed: the signed build needs Savi's Apple Development identity, and
fork PRs get no secrets. The pre-push hook keeps running the signed check on Savi's Macs.

## Recommended path

Go public, build betas on `xcode-27` with the newest 27.x it has, and move to 27.3 when the
image gets it. About a day of work, most of it Savi's clicks.

1. **Hygiene, before anything changes (under an hour, Savi).** Gitleaks is done and clean.
   Savi skims the `pr-assets` images and decides on the job-interviews line and the commit
   email.
2. **Lock down while still private (about 30 minutes, Savi in GitHub settings).** Move the
   seven secrets into `beta-release` (already there, see above); confirm `RELEASES_TOKEN` is fine-grained; add
   required reviewers to `beta-release` if he wants a second click before publishing;
   deregister the MacBook runner and stop the runner on the MacBook.
3. **One PR (about 2 hours, agent).** `beta.yml` back on `runs-on: xcode-27`, selecting the
   newest installed 27.x and reporting it; drop or relax `MORSE_XCODE` and
   `beta-runner-check.sh`; a superseding ADR for 0067 (where betas build) that also records
   the repo going public; a `checks.yml` running `just check --unsigned` on PRs; README,
   `docs/beta-runner.md` and `CLAUDE.md` updated; the `morse-beta` label guard in
   `guards.sh` kept or removed with the runner.
4. **Flip visibility (Savi, 1 minute),** then turn on fork PR approval, which only exists
   for public repos.
5. **First beta (about 20 minutes, `just beta`).** This is the real test of #186 to #195 on
   27.1 or 27.2. If it fails on an SDK difference, fix it or wait for 27.3.
6. **When 27.3 deploys (expected around 2026-12-21),** point the workflow at
   `/Applications/Xcode_27.3.app` so betas match the Macs again.
