"""Validate a signed beta and publish it, and publish a tested beta again as the stable
release. A beta publishes from a run on main that was requested, or from a push to main
whose commit passed the checks in the merge queue; a stable release only from a requested one.

`newest` prints the beta number testers are offered now (for scripts/beta-ship.sh),
`beta-version` the version the next beta of HEAD gets, and `checked <commit>` whether the
checks passed on that commit (exit status)."""
import base64
from datetime import datetime, timezone
import hashlib
import html
import itertools
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import urllib.request
from xml.sax.saxutils import escape, quoteattr
import xml.etree.ElementTree as ET

REPO = "minor-inventions/morse-releases"
FEED = "beta/appcast.xml"
DEVELOPMENT_FEED = "development/appcast.xml"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def gh(*args, payload=None, token=None):
    env = dict(os.environ, GH_TOKEN=token) if token else None
    run = subprocess.run(["gh", *args], input=json.dumps(payload).encode() if payload else None,
                         capture_output=True, env=env)
    if run.returncode:
        sys.stderr.buffer.write(run.stderr)
        raise subprocess.CalledProcessError(run.returncode, run.args, run.stdout, run.stderr)
    return run.stdout


def build_number(xml):
    version = ET.fromstring(xml).findtext(f"./channel/item/{SPARKLE}version")
    if not version or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", version):
        raise ValueError("Missing or invalid Sparkle version")
    return tuple(map(int, version.split(".")))


def validate(folder, version, build, track="beta"):
    if track not in ("beta", "development"):
        raise ValueError("Unknown prerelease track")
    xml = (folder / "appcast.xml").read_bytes()
    items = ET.fromstring(xml).findall("./channel/item")
    item, = items
    enclosure = item.find("enclosure")
    if not (re.fullmatch(rf"[0-9]+\.[0-9]+\.[0-9]+-{track}\.[1-9][0-9]*", version)
            and item.findtext(SPARKLE + "channel") == track
            and item.findtext(SPARKLE + "shortVersionString") == version
            and item.findtext(SPARKLE + "version") == build
            and enclosure is not None and enclosure.get(SPARKLE + "edSignature")
            and enclosure.get("length") == str((folder / "Morse.dmg").stat().st_size)
            and enclosure.get("url") == f"https://github.com/{REPO}/releases/download/v{version}/Morse.dmg"):
        raise ValueError("Unexpected prerelease metadata")
    return xml


def require_requested_run():
    if not (os.getenv("GITHUB_EVENT_NAME") == "workflow_dispatch" and os.getenv("GITHUB_REF") == "refs/heads/main"
            and os.getenv("GITHUB_REPOSITORY") == "minor-inventions/morse"):
        raise ValueError("Publishing requires a requested run on main")


def checked(commit, github=gh, token=None, wait=time.sleep):
    """Whether the checks passed on exactly this commit: in the merge queue, which then puts
    that commit on main, or, for a commit from before the queue, on its push to main. Waits
    for a run that is still finishing. A failed read raises; it never looks like "not checked"."""
    if not re.fullmatch(r"[0-9a-f]{40}", commit or ""):
        return False
    for _ in range(18):
        conclusions = json.loads(github(
            "api", f"repos/minor-inventions/morse/actions/workflows/checks.yml/runs?head_sha={commit}",
            "--jq", '[.workflow_runs[] | select(.event == "merge_group" and (.head_branch | startswith("gh-readonly-queue/main/"))'
            ' or .event == "push" and .head_branch == "main") | .conclusion]',
            token=token))
        if "success" in conclusions:
            return True
        if None not in conclusions:
            return False
        wait(10)
    raise TimeoutError(f"The checks on {commit} are still running after 3 minutes")


def beta_run(github=gh):
    """A request, or a push to main of this repository whose commit passed the merge queue."""
    event = os.getenv("GITHUB_EVENT_NAME")
    if not (os.getenv("GITHUB_REF") == "refs/heads/main"
            and os.getenv("GITHUB_REPOSITORY") == "minor-inventions/morse"):
        return False
    if event == "workflow_dispatch":
        return True
    # The job's own token reads this repository's runs, whatever token publishes.
    return event == "push" and checked(os.getenv("GITHUB_SHA"), github, os.getenv("CHECKS_TOKEN"))


def beta_feed(github, path=FEED):
    """The feed testers read and its blob SHA, or (None, None) before the first beta.
    A failed read must never look like an empty feed."""
    tree = json.loads(github("api", f"repos/{REPO}/git/trees/main?recursive=1"))
    if tree.get("truncated"):
        raise ValueError("Incomplete release tree")
    current = next((entry for entry in tree["tree"] if entry["path"] == path), None)
    if not current:
        return None, None
    return current["sha"], github("api", f"repos/{REPO}/git/blobs/{current['sha']}",
                                  "-H", "Accept: application/vnd.github.raw+json")


def newest(github=gh):
    """The beta number in the feed testers read, or None before the first beta."""
    _, xml = beta_feed(github)
    return build_number(xml)[0] if xml else None


def parse_version(text):
    return tuple(map(int, text.split(".")))


def next_version(marketing, tags, prefix="v"):
    """Shared VERSION, unless a stable release of it or later is out:
    then the patch after the newest, so betas never need a manual bump."""
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", marketing):
        raise ValueError("Expected a three-part VERSION")
    released = [parse_version(t[len(prefix):]) for t in tags
                if re.fullmatch(re.escape(prefix) + r"[0-9]+\.[0-9]+\.[0-9]+", t)]
    wanted = parse_version(marketing)
    if not released or max(released) < wanted:
        return marketing
    major, minor, patch = max(released)
    return f"{major}.{minor}.{patch + 1}"


def released_version(stable):
    """The version of a stable feed, like 0.4.0."""
    version = ET.fromstring(stable).findtext(f"./channel/item/{SPARKLE}shortVersionString") or ""
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Unexpected stable version")
    return version


def beta_version(root=Path("."), stable=None):
    """The next beta of HEAD. Past both this repository's tags and the stable feed, so a
    stable release whose tag step failed still moves betas on."""
    if stable is None:
        stable = urllib.request.urlopen(f"https://github.com/{REPO}/releases/latest/download/appcast.xml",
                                        timeout=60).read()
    return platform_version(root, "v", released_version(stable))


def platform_version(root, prefix, stable=None):
    """Both targets count the same history. Each advances past its own stable releases."""
    marketing = (root / "VERSION").read_text().strip()
    git = lambda *args: subprocess.check_output(["git", "-C", str(root), *args], text=True).strip()
    if git("rev-parse", "--is-shallow-repository") != "false":
        raise ValueError("Need full history for release numbering")
    count = git("rev-list", "--count", "HEAD")
    tags = git("tag", "-l", prefix + "*").split()
    if stable:
        tags.append(prefix + stable)
    return f"{next_version(marketing, tags, prefix)}-beta.{count}"


def publish(folder, version, build, github=gh, track="beta", notes=""):
    path = DEVELOPMENT_FEED if track == "development" else FEED
    if track == "development":
        require_requested_run()
    elif not beta_run(github):
        raise ValueError("Publishing requires a beta run on main")
    xml = validate(folder, version, build, track)
    sha = previous_sha(github, xml, path)
    stable = github("release", "download", "--repo", REPO, "--pattern", "appcast.xml", "-O", "-")
    if build_number(stable) >= build_number(xml):
        raise ValueError("Stable already supersedes this beta")
    # A stable release of this version can come out while the beta builds: then the
    # beta could never be promoted. The next run takes the next version.
    released = released_version(stable)
    if parse_version(released) >= parse_version(version.split("-")[0]):
        raise ValueError(f"Morse {released} is already out, so this beta can't become it")
    upload(github, f"v{version}", f"Morse {version}", notes, [folder / "Morse.dmg", folder / "appcast.xml"], prerelease=True)
    # A feed outage must never free a published tag for a different binary.
    advance_feed(github, xml, version, sha, path)


def previous_sha(github, xml, path):
    # The feed's blob SHA makes the update atomic, even when two merges finish out of order.
    sha, previous = beta_feed(github, path)
    require_older(previous, xml)
    return sha


def require_older(previous, xml):
    if previous and build_number(previous) >= build_number(xml):
        raise ValueError("Beta feed is already at this build or newer")


def advance_feed(github, xml, version, sha, path):
    payload = dict(message=f"Offer Morse {version}", branch="main", content=base64.b64encode(xml).decode())
    for attempt in range(3):
        if sha:
            payload["sha"] = sha
        try:
            github("api", f"repos/{REPO}/contents/{path}", "--method", "PUT", "--input", "-", payload=payload)
            return
        except subprocess.CalledProcessError:
            new_sha, current = beta_feed(github, path)
            # The update landed and only GitHub's answer was lost: testers are offered this release.
            if current == xml:
                return
            require_older(current, xml)
            # Do not retry an auth error or re-upload an immutable release.
            if not new_sha or new_sha == sha or attempt == 2:
                raise
            sha = new_sha


def beta_fields(name):
    """0.4.0-beta.264 is stable version 0.4.0, build 264.1 (scripts/release-version.sh)."""
    match = re.fullmatch(r"([0-9]+\.[0-9]+\.[0-9]+)-beta\.([1-9][0-9]*)", name)
    if not match:
        raise ValueError("Expected a beta like 0.4.0-beta.264")
    return match[1], f"{match[2]}.1"


def describe(notes):
    """Notes for Sparkle's update window, in order: runs of "- " lines become lists and other
    lines paragraphs, all escaped so the notes can't add markup of their own."""
    lines = filter(None, map(str.strip, notes.splitlines()))
    body = ""
    for listed, group in itertools.groupby(lines, lambda line: line.startswith("- ")):
        if listed:
            body += "<ul>" + "".join(f"<li>{html.escape(x[2:].strip())}</li>" for x in group) + "</ul>"
        else:
            body += "".join(f"<p>{html.escape(x)}</p>" for x in group)
    return f"<description><![CDATA[{body}]]></description>" if body else ""


def stable_feed(beta_xml, version, notes, now=None):
    """The beta's item as a stable one: same build, download size and update signature,
    no channel, the stable version and URL. Unsigned: sign_update signs it next."""
    item = ET.fromstring(beta_xml).find("./channel/item")
    enclosure = item.find("enclosure")
    date = (now or datetime.now(timezone.utc)).strftime("%a, %d %b %Y %H:%M:%S +0000")
    url = f"https://github.com/{REPO}/releases/download/v{version}/Morse.dmg"
    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Morse</title>
        <item>
            <title>Morse {escape(version)}</title>
            <pubDate>{date}</pubDate>
            <sparkle:version>{escape(item.findtext(SPARKLE + "version"))}</sparkle:version>
            <sparkle:shortVersionString>{escape(version)}</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>{escape(item.findtext(SPARKLE + "minimumSystemVersion"))}</sparkle:minimumSystemVersion>
            {describe(notes)}
            <enclosure url={quoteattr(url)}
                type="application/octet-stream" sparkle:edSignature={quoteattr(enclosure.get(SPARKLE + "edSignature"))} length={quoteattr(enclosure.get("length"))}/>
        </item>
    </channel>
</rss>
""".encode()


def validate_stable(folder, version, build):
    xml = (folder / "appcast.xml").read_bytes()
    item, = ET.fromstring(xml).findall("./channel/item")
    enclosure = item.find("enclosure")
    if not (re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
            and item.find(SPARKLE + "channel") is None
            and item.findtext(SPARKLE + "shortVersionString") == version
            and item.findtext(SPARKLE + "version") == build
            and enclosure is not None and enclosure.get(SPARKLE + "edSignature")
            and enclosure.get("length") == str((folder / "Morse.dmg").stat().st_size)
            and enclosure.get("url") == f"https://github.com/{REPO}/releases/download/v{version}/Morse.dmg"):
        raise ValueError("Unexpected stable metadata")
    return xml


def download(item):
    """What a rerun must find again: the build, version, download and its signature."""
    item = ET.fromstring(item).find("./channel/item")
    enclosure = item.find("enclosure")
    return (item.findtext(SPARKLE + "version"), item.findtext(SPARKLE + "shortVersionString"),
            item.find(SPARKLE + "channel") is None, enclosure.get("url"),
            enclosure.get("length"), enclosure.get(SPARKLE + "edSignature"))


def existing(tag, github=gh):
    """The release at this tag, or its draft, or None. Lists them all, because `gh release view`
    can say "not found" when reading a draft failed."""
    lines = github("api", f"repos/{REPO}/releases?per_page=100", "--paginate",
                   "--jq", ".[] | {id, tag_name, draft, prerelease, assets: [.assets[] | {name, state, digest}]}")
    found = [release for release in map(json.loads, lines.splitlines()) if release["tag_name"] == tag]
    published = [release for release in found if not release["draft"]]
    if not published and len(found) > 1:
        raise ValueError(f"More than one draft of {tag}. Delete them, never a published release, and run this again")
    return next(iter(published or found), None)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def matches(found, files, prerelease, draft=False):
    return (bool(found) and found["draft"] in (False, draft) and found["prerelease"] == prerelease
            and {a["name"]: a.get("digest") for a in found["assets"]}
            == {p.name: "sha256:" + digest(p) for p in files})


def different(tag):
    return ValueError(f"Refusing to replace {tag}: its files differ. If it is an unfinished draft, "
                      "delete the draft and run this again. Never delete a published release")


def upload(github, tag, title, notes, files, prerelease=False, latest=False):
    """Publish exactly these files at this tag, or finish doing so. They go up as a draft first:
    when `gh release create` loses the answer to its last step, it deletes the release, even one
    that went live. From then on it's that one release by id: a tag can have other drafts."""
    found = existing(tag, github)
    if found is None:
        refs = json.loads(github("api", f"repos/{REPO}/git/matching-refs/tags/{tag}"))
        if any(ref["ref"] == f"refs/tags/{tag}" for ref in refs):
            raise ValueError(f"{tag} was published and lost its release. Never reuse it: ship a later beta, or a later stable version")
        github("release", "create", tag, "--repo", REPO, "--draft", *(["--prerelease"] if prerelease else []),
               "--title", title, "--notes", notes or title, *map(str, files))
        for seconds in range(6):  # a new draft can take a moment to be listed
            time.sleep(seconds)
            found = existing(tag, github)
            if found:
                break
    if not matches(found, files, prerelease, draft=True):
        raise different(tag)
    if found["draft"]:
        release = f"repos/{REPO}/releases/{found['id']}"
        try:
            github("api", release, "--method", "PATCH", "-F", "draft=false", "-f", f"make_latest={str(latest).lower()}")
        except subprocess.CalledProcessError:
            if json.loads(github("api", release))["draft"]:
                raise
        if not matches(json.loads(github("api", release)), files, prerelease):
            raise different(tag)


def promote(folder, version, build, notes, github=gh):
    """Publish the checked stable files as the latest release. A rerun after this
    succeeded finds the same release complete and leaves it alone; anything else
    already at that version stops it."""
    require_requested_run()
    xml = validate_stable(folder, version, build)
    release = existing(f"v{version}", github)
    if release is not None and not release["draft"]:
        assets = {asset["name"]: asset["digest"] for asset in release["assets"]}
        published = github("release", "download", f"v{version}", "--repo", REPO, "--pattern", "appcast.xml", "-O", "-")
        if (release["prerelease"] or download(published) != download(xml)
                or assets.get("Morse.dmg") != "sha256:" + digest(folder / "Morse.dmg")):
            raise ValueError(f"Morse {version} is already out, but not as these files")
        print(f"Morse {version} was already published")
        return
    stable = github("release", "download", "--repo", REPO, "--pattern", "appcast.xml", "-O", "-")
    if build_number(stable) >= build_number(xml):
        raise ValueError("The stable release is already at this build or newer")
    upload(github, f"v{version}", f"Morse {version}", notes.strip(), [folder / "Morse.dmg", folder / "appcast.xml"], latest=True)


if __name__ == "__main__":
    mode, *args = sys.argv[1:]
    if mode == "development-version":
        require_requested_run()
        print(beta_version().replace("-beta.", "-development."))
        sys.exit()
    if mode in ("newest", "beta-version"):
        print((newest() or "") if mode == "newest" else beta_version())
        sys.exit()
    if mode == "checked":  # checked <commit>: exits 0 if the checks passed on it, 3 if not
        commit, = args
        sys.exit(0 if checked(commit) else 3)
    if mode in ("verify", "publish"):
        name, = args
        count = subprocess.check_output(["git", "rev-list", "--count", "HEAD"], text=True).strip()
        track = os.getenv("MORSE_TRACK", "beta")
        if track not in ("development", "beta") or not name.endswith(f"-{track}.{count}"):
            sys.exit("Expected a prerelease for this commit and track")
        build = f"{count}.2" if track == "development" else f"{count}.1"
        folder = Path(".build/release") / name
        if mode == "publish":
            notes = subprocess.check_output(["scripts/release-notes.sh", "mac", "HEAD"], text=True)
            publish(folder, name, build, track=track, notes=notes)
        else:
            validate(folder, name, build, track=track)
    elif mode == "check-beta":  # check-beta <folder> <beta>: the downloaded beta's files
        folder, name = args
        item = ET.fromstring(validate(Path(folder), name, beta_fields(name)[1])).find("./channel/item")
        print(item.find("enclosure").get(SPARKLE + "edSignature"), item.findtext(SPARKLE + "minimumSystemVersion") or "")
        sys.exit()
    elif mode == "stable-feed":  # stable-feed <beta appcast> <beta> <notes file>: prints it, unsigned
        feed, name, notes = args
        sys.stdout.buffer.write(stable_feed(Path(feed).read_bytes(), beta_fields(name)[0], Path(notes).read_text()))
        sys.exit()
    elif mode == "check-stable":  # check-stable <folder> <beta>
        folder, name = args
        validate_stable(Path(folder), *beta_fields(name))
    elif mode == "promote":  # promote <folder> <beta> <notes file>
        folder, name, notes = args
        promote(Path(folder), *beta_fields(name), Path(notes).read_text())
    else:
        sys.exit(f"Unknown mode {mode}")
    print(f"Morse {name} passed {mode}")
