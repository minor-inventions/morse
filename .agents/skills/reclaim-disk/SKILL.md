---
name: reclaim-disk
description: Free disk space on this Mac from old Morse worktrees and build caches without losing work. Use when the disk is nearly full, a build or install fails for no clear reason, or someone says "free up space", "clean up worktrees" or "reclaim disk".
---

# Reclaim disk

Every Morse session builds in its own worktree, and each one carries 4–60 GB of build
output and model downloads. They pile up fast. A full disk rarely says so: it shows up as a
build, test or install failing on a file that's plainly there. Check `df -h /` first when
that happens.

## 1. Look

Run `scripts/reclaim-scan.sh` (add `--fast` to skip sizes). It changes nothing. It prints
free space, the caches outside the repo, and every worktree with its build size, changed
files, commits found nowhere else, days since it changed, and a verdict.

Then check which worktrees live sessions are using (`list_sessions`, or ask). The scan
can't tell, and removing a folder under a running session breaks it.

## 2. Sort

Every candidate is one of three kinds:

- **Rebuilt on demand.** `.build` folders, Xcode's DerivedData, the SwiftPM cache. No source
  lives there. Deleting them costs a slower next build. `scripts/seed-packages.sh` copies
  package downloads from another checkout, so keep at least one built checkout (main) to
  seed from.
- **Safe to remove.** A worktree with no changed files whose commits are all on a branch or
  on GitHub. Removing it deletes the folder only. The branch and its history stay in the
  shared `.git`.
- **Keep.** Changed or new files, or commits no branch, tag or remote holds (a detached
  HEAD with its own commits looks clean but isn't safe). Never stash to make one look clean:
  the stash is shared by every worktree.

Always keep the main checkout, the worktree this session runs in, and any worktree a live
session is using. Whether the work in a worktree still matters is the user's call; you
judge only whether removing it loses data.

## 3. Propose

Show the options ranked by space actually measured, each with its kind. Get a yes. If free
space is under 1 GB, say that even small writes may fail, and offer the user the command
to run themselves.

## 4. Remove one at a time, and check each

Just before each removal, run `git status --porcelain` in it again; state may have changed
while the user decided. Remove worktrees with `git worktree remove <path>` (never `rm`,
which leaves git's record behind). Check that the path is gone before moving on, and report
any that isn't as a failure. Finish with `git worktree prune` and `df -h /`, and report the
space freed as measured, with what you skipped and why.

Branches of removed worktrees stay. Deleting branches is a separate step that needs the
user's explicit yes.
