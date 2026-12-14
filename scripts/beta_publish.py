"""Validate the signed beta, then publish only on an explicitly enabled main push."""
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

REPO = "minor-inventions/morse-releases"
FEED = "beta/appcast.xml"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def gh(*args, payload=None):
    return subprocess.check_output(
        ["gh", *args], input=json.dumps(payload).encode() if payload else None
    )


def build_number(xml):
    version = ET.fromstring(xml).findtext(f"./channel/item/{SPARKLE}version")
    if not version or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", version):
        raise ValueError("Missing or invalid Sparkle version")
    return tuple(map(int, version.split(".")))


def validate(folder, version, build):
    xml = (folder / "appcast.xml").read_bytes()
    items = ET.fromstring(xml).findall("./channel/item")
    item, = items
    enclosure = item.find("enclosure")
    if not (re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*", version)
            and item.findtext(SPARKLE + "channel") == "beta"
            and item.findtext(SPARKLE + "shortVersionString") == version
            and item.findtext(SPARKLE + "version") == build
            and enclosure is not None and enclosure.get(SPARKLE + "edSignature")
            and enclosure.get("length") == str((folder / "Morse.dmg").stat().st_size)
            and enclosure.get("url") == f"https://github.com/{REPO}/releases/download/v{version}/Morse.dmg"):
        raise ValueError("Unexpected beta metadata")
    return xml


def publish(folder, version, build, github=gh):
    if not (os.getenv("GITHUB_EVENT_NAME") == "push" and os.getenv("GITHUB_REF") == "refs/heads/main"
            and os.getenv("GITHUB_REPOSITORY") == "minor-inventions/morse"
            and os.getenv("MORSE_AUTO_BETA") == "enabled"):
        raise ValueError("Publishing requires an enabled main push")
    xml = validate(folder, version, build)
    sha = previous_sha(github, xml)
    stable = github("release", "download", "--repo", REPO, "--pattern", "appcast.xml", "-O", "-")
    if build_number(stable) >= build_number(xml):
        raise ValueError("Stable already supersedes this beta")
    github("release", "create", f"v{version}", "--repo", REPO, "--title", f"Morse {version}",
           "--prerelease", "--latest=false", str(folder / "Morse.dmg"), str(folder / "appcast.xml"))
    advance_feed(github, xml, version, sha)


def previous_sha(github, xml):
    # A failed read must never look like an empty feed. Use its blob SHA for an
    # atomic update, including when two merges finish out of order.
    tree = json.loads(github("api", f"repos/{REPO}/git/trees/main?recursive=1"))
    if tree.get("truncated"):
        raise ValueError("Incomplete release tree")
    current = next((entry for entry in tree["tree"] if entry["path"] == FEED), None)
    if current:
        previous = github("api", f"repos/{REPO}/git/blobs/{current['sha']}",
                          "-H", "Accept: application/vnd.github.raw+json")
        if build_number(previous) >= build_number(xml):
            raise ValueError("Beta feed is already at this build or newer")
        return current["sha"]
    return None


def advance_feed(github, xml, version, sha):
    payload = dict(message=f"Offer Morse {version}", branch="main", content=base64.b64encode(xml).decode())
    for attempt in range(3):
        if sha:
            payload["sha"] = sha
        try:
            github("api", f"repos/{REPO}/contents/{FEED}", "--method", "PUT", "--input", "-", payload=payload)
            return
        except subprocess.CalledProcessError:
            # Do not retry an auth error or re-upload an immutable release.
            new_sha = previous_sha(github, xml)
            if not new_sha or new_sha == sha or attempt == 2:
                raise
            sha = new_sha


if __name__ == "__main__":
    mode, name = sys.argv[1:]
    count = subprocess.check_output(["git", "rev-list", "--count", "HEAD"], text=True).strip()
    if mode not in ("verify", "publish") or not name.endswith(f"-beta.{count}"):
        sys.exit("Expected a beta for this commit")
    action = publish if mode == "publish" else validate
    action(Path(".build/release") / name, name, f"{count}.1")
    print(f"Morse {name} passed {mode}")
