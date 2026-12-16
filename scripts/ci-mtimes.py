#!/usr/bin/env python3
"""ci-mtimes.py: give every tracked file a modification time that only its content decides.

A fresh checkout stamps every file "now", so a build restored from the cache recompiles all
of our code. This stamps each file with the commit that last changed it on the first-parent
line (merge commits, such as a pull request's test merge, count with everything they bring
in): the second of that commit's time, plus nanoseconds taken from its hash. Two checkouts
then agree on a file's time exactly when they agree on its content, so the cached build
recompiles only what changed. Used by .github/workflows/checks.yml and warm.yml, never on
your own Mac. Needs the full history (`fetch-depth: 0`).
"""
import os
import subprocess
import sys

if os.environ.get("GITHUB_ACTIONS") != "true":
    sys.exit("ci-mtimes: only for CI checkouts")
if subprocess.run(["git", "rev-parse", "--is-shallow-repository"], capture_output=True,
                  text=True, check=True).stdout.strip() != "false":
    sys.exit("ci-mtimes: needs the full history (fetch-depth: 0)")

left = set(subprocess.run(["git", "ls-files", "-z"], capture_output=True, check=True)
           .stdout.decode().split("\0")) - {""}
log = subprocess.Popen(
    ["git", "-c", "core.quotePath=off", "log", "--first-parent", "-m", "--no-renames",
     "--name-only", "--format=\x01%H %ct", "-z"],
    stdout=subprocess.PIPE)
stamp = None
for entry in log.stdout.read().decode().split("\0"):
    for part in entry.split("\n"):
        if part.startswith("\x01"):
            sha, seconds = part[1:].split()
            stamp = int(seconds) * 1_000_000_000 + int(sha[:8], 16) % 1_000_000_000
        elif part in left:
            os.utime(part, ns=(stamp, stamp), follow_symlinks=False)
            left.discard(part)
    if not left:
        log.kill()
        break
log.wait()
if left:
    print(f"ci-mtimes: {len(left)} tracked files have no commit, left as they are")
