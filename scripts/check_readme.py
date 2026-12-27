"""Offline checks for the project README. --pr also reviews the GitHub event."""

import argparse
import json
import os
import re
import subprocess
from pathlib import Path
from urllib.parse import unquote, urlsplit


def read(path):
    return Path(path).read_text(encoding="utf-8")


def links(markdown):
    # The README uses inline Markdown links and HTML for centered links and pictures.
    for match in re.finditer(r"""\]\(([^)\s]+)|\b(?:href|src|srcset)=["']([^"']+)""", markdown):
        yield match[1] or match[2]


def headings(markdown):
    # GitHub IDs for the plain ATX headings used by the guide and development docs.
    for title in re.findall(r"^#{1,6} +(.+)$", markdown, re.MULTILINE):
        yield re.sub(r"[^\w -]", "", title.lower()).strip().replace(" ", "-")


def check_links(markdown):
    for link in links(markdown):
        url = urlsplit(link)
        if url.scheme or url.netloc:
            continue
        target = Path(unquote(url.path) or "README.md")
        if not target.resolve().is_relative_to(Path.cwd()) or not target.exists():
            yield f"Missing local target: {link}"
        elif url.fragment and target.suffix == ".md" and unquote(url.fragment) not in headings(read(target)):
            yield f"Missing heading: {link}"


def check_install(markdown):
    version = re.search(r'^ +macOS: *"?([\d.]+)', read("project.yml"), re.MULTILINE)
    if not version:
        yield "Cannot find the macOS deployment target in project.yml"
    else:
        minimum = version[1].removesuffix(".0")
        if not re.search(rf"macOS {re.escape(minimum)}(?![.\d])", markdown):
            yield f"Document the minimum from project.yml: macOS {minimum}"

    repo = re.search(r'^RELEASES_REPO="([^"]+)"', read("scripts/release.sh"), re.MULTILINE)
    if not repo:
        yield "Cannot find RELEASES_REPO in scripts/release.sh"
    else:
        url = f"https://github.com/{repo[1]}/releases/latest/download/Morse.dmg"
        downloads = [link for link in links(markdown) if link.endswith(".dmg")]
        if not downloads or any(link != url for link in downloads):
            yield f"Use the stable download URL: {url}"

    recipes = read("justfile")
    for name in set(re.findall(r"(?:^|`)just ([\w-]+)", markdown, re.MULTILINE)):
        if not re.search(rf"^{re.escape(name)}(?: |:)", recipes, re.MULTILINE):
            yield f"Unknown just recipe: {name}"


# Include removals and moves out of these paths, not just newly added features.
PRODUCT = (
    "App/",
    "Packages/MorseKit/Sources/",
    "Packages/MorseShared/Sources/",
    "docs/brand/",
    "docs/images/",
    "scripts/release",
    "scripts/promote",
    "scripts/install",
)
PUBLIC = {
    "project.yml",
    "justfile",
    "Packages/MorseKit/Package.swift",
    "Packages/MorseShared/Package.swift",
    "LICENSE",
    "SECURITY.md",
    "SCOPE.md",
    "VISION.md",
    "docs/guide.md",
    "docs/development.md",
    "docs/RELEASING.md",
    ".github/workflows/stable.yml",
    ".github/workflows/beta.yml",
}


def check_review(paths, body):
    if "README.md" in paths or not any(p in PUBLIC or p.startswith(PRODUCT) for p in paths):
        return
    visible = re.sub(r"<!--.*?-->", "", body or "", flags=re.DOTALL)
    if not re.search(
        r"^(?:- )?README unchanged because[ \t]+\S+[ \t]+\S", visible, re.MULTILINE | re.IGNORECASE
    ):
        yield (
            "Review README.md for additions, changes and removals. Update it or add a line "
            "to the PR description starting with 'README unchanged because ' and explain why."
        )


def check_pr(pr):
    base, head = pr["base"]["sha"], pr["head"]["sha"]
    changed = subprocess.check_output(
        ["git", "diff", "--name-only", "--no-renames", "-z", f"{base}...{head}", "--"]
    )
    return check_review(os.fsdecode(changed).split("\0"), pr["body"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pr", action="store_true", help="check the pull request description")
    args = parser.parse_args()
    markdown = read("README.md")
    errors = [*check_links(markdown), *check_install(markdown)]
    if args.pr:
        errors.extend(check_pr(json.loads(read(os.environ["GITHUB_EVENT_PATH"]))["pull_request"]))
    if errors:
        raise SystemExit("\n".join(f"README.md: {error}" for error in errors))
    print("README checks passed")
