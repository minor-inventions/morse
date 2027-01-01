#!/usr/bin/env python3
"""New features are decided in Core, in Blood, so the Mac and Omarchy can't drift (ADR 0098).

Swift written before this rule is listed in Core/swift.txt and moves one feature at a time. Any other
Swift file in MorseKit fails here unless it's listed with the reason it can only be on the Mac:

    Packages/MorseKit/Sources/MorseAudio/Tap.swift: Core Audio's tap, a macOS device

A listed file that's gone fails too, so the list only shrinks. It can't see a decision added to a
file that's already listed: reviewers look for those.
"""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def problems(listing: str, files: set[str]) -> list[str]:
    out, listed, waiting = [], set(), False
    for line in listing.splitlines():
        if line.startswith("# "):
            waiting = line == "# Written before the rule"
        elif line.strip():
            path, _, reason = line.partition(": ")
            listed.add(path)
            if not waiting and not reason.strip():
                out.append(f"{path}: say why only the Mac can have it, after a colon")
            if path not in files:
                out.append(f"{path}: gone, so remove it from Core/swift.txt")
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
        return 0
    sources = ROOT / "Packages/MorseKit/Sources"
    files = {str(path.relative_to(ROOT)) for path in sources.rglob("*.swift")}
    found = problems((ROOT / "Core/swift.txt").read_text(), files)
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
