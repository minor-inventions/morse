#!/usr/bin/env python3
"""New features are decided in Core, in Blood, so the Mac and Omarchy can't drift (ADR 0098).

Swift written before this rule is listed in Core/swift.txt and moves one feature at a time. Any other
Swift file in MorseKit fails here unless it's listed with the reason it can only be on the Mac:

    Packages/MorseKit/Sources/MorseAudio/Tap.swift: Core Audio's tap, a macOS device

A listed file that's gone fails too, and so does adding to the old files, so that list only shrinks. It
covers MorseKit's sources: App/ holds no logic, which other checks and reviewers look after. It can't see a
decision added to a file that's already listed: reviewers look for those.
"""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


OLD = "# Written before the rule"


def old(listing: str) -> set[str]:
    return {line for line in listing.partition(OLD)[2].splitlines() if line.strip()}


def problems(listing: str, files: set[str], before: str = "") -> list[str]:
    out, listed, waiting = [], set(), False
    for line in listing.splitlines():
        if line.startswith("# "):
            waiting = line == OLD
        elif line.strip():
            path, _, reason = line.partition(": ")
            listed.add(path)
            if not waiting and not reason.strip():
                out.append(f"{path}: say why only the Mac can have it, after a colon")
            if path not in files:
                out.append(f"{path}: gone, so remove it from Core/swift.txt")
    if before:
        for path in sorted(old(listing) - old(before)):
            out.append(f"{path}: wasn't written before the rule, so it can't be listed there")
    for path in sorted(files - listed):
        out.append(f"{path}: new Swift. Decide in Core/src and keep this to calling it, then list it in Core/swift.txt "
                   "with the reason this part has to be on the Mac")
    return out


def main() -> int:
    if sys.argv[1:] == ["test"]:
        listing = "# Only on the Mac\na.swift: a device\nb.swift\n# Written before the rule\nc.swift\ngone.swift\n"
        found = problems(listing, {"a.swift", "b.swift", "c.swift", "new.swift"})
        assert [line.split(":")[0] for line in found] == ["b.swift", "gone.swift", "new.swift"], found
        assert problems(listing.replace("gone.swift\n", "").replace("b.swift\n", ""), {"a.swift", "c.swift"}) == []
        assert problems(listing, {"a.swift", "c.swift"}, listing.replace("c.swift\n", ""))[-1].startswith("c.swift: wasn't")
        return 0
    sources = ROOT / "Packages/MorseKit/Sources"
    files = {str(path.relative_to(ROOT)) for path in sources.rglob("*.swift")}
    def git(*args: str) -> str:
        """Nothing without the main branch here."""
        return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=False).stdout

    # The change that adds the list compares with the Swift already on main.
    before = git("show", "origin/main:Core/swift.txt") or OLD + "\n" + git("ls-tree", "-r", "--name-only", "origin/main", "Packages/MorseKit/Sources")
    found = problems((ROOT / "Core/swift.txt").read_text(), files, before if before.strip() != OLD else "")
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
