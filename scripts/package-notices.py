"""Print notices from the Mac app's pinned package sources after just build."""

import json
import subprocess
from pathlib import Path


def notices(repo, revision, prefix=Path()):
    """Read committed files, including the exact submodules pinned by MLX."""
    def git(*args):
        return subprocess.check_output(["git", "-C", repo, *args], text=True)

    for entry in git("ls-tree", "-rz", revision).split("\0"):
        if not entry:
            continue
        metadata, name = entry.split("\t", 1)
        _mode, kind, sha = metadata.split()
        path = Path(name)
        if kind == "commit":
            yield from notices(repo / path, sha, prefix / path)
        elif kind == "blob" and (
            path.name.lower() in {"license", "license.md", "license.txt", "license.mit", "notice", "notice.txt", "copying"}
            or "ThirdPartyLicenses" in path.parts
        ):
            yield prefix / path, git("cat-file", "blob", sha)


def main():
    root = Path(".build/xcode/SourcePackages/checkouts")
    checkouts = {item.name.lower(): item for item in root.iterdir()}
    pins = json.loads(Path("Packages/MorseKit/Package.resolved").read_text())["pins"]
    print("Swift package notices for Morse")
    print("Includes dependencies used by build tools and optional features.")
    for pin in sorted(pins, key=lambda p: p["identity"]):
        package = checkouts[pin["identity"]]
        revision = pin["state"]["revision"]
        files = list(notices(package, revision))
        if not any(len(path.parts) == 1 for path, _ in files):
            raise SystemExit(f"Missing top-level license for {package.name}")
        print(f"\n{'=' * 72}\n{package.name} {pin['state'].get('version', revision)}")
        print(pin["location"])
        for path, text in files:
            print(f"\n--- {path} ---\n")
            print("\n".join(line.rstrip() for line in text.strip().splitlines()))


if __name__ == "__main__":
    main()
