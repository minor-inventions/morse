"""Publish signed Arch packages separately from Sparkle and GitHub Latest."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import beta_publish as release

PREFIX = "omarchy-v"
REPO = release.REPO


def fields(beta):
    release.beta_fields(beta)
    version, build = beta.split("-beta.")
    return version, int(build)


def tag(beta, channel):
    version, _ = fields(beta)
    return PREFIX + {"beta": beta, "stable": version}[channel]


def filenames(beta):
    version, build = fields(beta)
    return [f"morse-{version}.{build}-1-x86_64.pkg.tar.zst", "morse.db"]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(folder, beta, commit):
    if not re.fullmatch("[0-9a-f]{40}", commit):
        raise ValueError("Invalid source commit")
    return {"beta": beta, "commit": commit,
            "sha256": {name: digest(folder / name) for name in filenames(beta)}}


def feed(channel, github):
    sha, data = release.beta_feed(github, f"omarchy/{channel}.json")
    if data is None:
        return None, None
    entry = json.loads(data)
    if entry["tag"] != tag(entry["beta"], channel):
        raise ValueError("Unexpected Omarchy feed")
    return sha, entry


def assets(beta):
    for name in [*filenames(beta), "manifest.json"]:
        yield name
        yield name + ".sig"


def existing(name, github):
    try:
        return json.loads(github("release", "view", name, "--repo", REPO,
                                 "--json", "isDraft,isPrerelease,assets"))
    except subprocess.CalledProcessError as error:
        if b"release not found" not in (error.stderr or b""):
            raise
        return None


def matches(found, name, files, prerelease, github):
    if not found or found["isDraft"] or found["isPrerelease"] != prerelease:
        return False
    hashes = {a["name"]: a.get("digest") for a in found["assets"]}
    if set(hashes) != {p.name for p in files}:
        return False
    for path in files:
        if hashes[path.name]:
            if hashes[path.name] != "sha256:" + digest(path):
                return False
        elif github("release", "download", name, "--repo", REPO, "--pattern", path.name, "-O", "-") != path.read_bytes():
            return False
    return True


def offer(folder, meta, channel, notes, github=release.gh):
    """Upload once, then advance only this channel using the previous blob SHA."""
    beta = meta["beta"]
    name = tag(beta, channel)
    version, build = fields(beta)
    sha, current = feed(channel, github)
    entry = dict(meta, tag=name)
    files = [folder / f for f in assets(beta)]
    if channel == "stable":
        source = tag(beta, "beta")
        if not matches(existing(source, github), source, files, True, github):
            raise ValueError("Promotion requires the exact files of a published beta")
    if current == entry:
        if not matches(existing(name, github), name, files, channel == "beta", github):
            raise ValueError("Omarchy feed and release disagree")
        return
    if current:
        old, number = fields(current["beta"])
        if (number >= build or release.parse_version(old) > release.parse_version(version)
                or (channel == "stable" and old == version)):
            raise ValueError("Omarchy already offers this version or newer")
    if channel == "beta":
        _, stable = feed("stable", github)
        if stable:
            old, number = fields(stable["beta"])
            if number >= build or release.parse_version(old) >= release.parse_version(version):
                raise ValueError("Omarchy stable already supersedes this beta")
    found = existing(name, github)
    if found is None:
        github("release", "create", name, "--repo", REPO, "--latest=false",
               *(["--prerelease"] if channel == "beta" else []),
               "--title", "Morse for Omarchy " + name[len(PREFIX):], "--notes", notes or name,
               *map(str, files))
    elif not matches(found, name, files, channel == "beta", github):
        raise ValueError("Refusing to replace an existing Omarchy release")
    content = json.dumps(entry, sort_keys=True).encode()
    body = dict(message=f"Offer {name}", branch="main", content=base64.b64encode(content).decode())
    if sha:
        body["sha"] = sha
    github("api", f"repos/{REPO}/contents/omarchy/{channel}.json",
           "--method", "PUT", "--input", "-", payload=body)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def plan(requested):
    """Resolve a promotion from the tested beta, never today's checkout."""
    if (os.environ.get("GITHUB_ACTIONS") != "true" or git("rev-parse", "--is-shallow-repository") != "false"
            or os.environ.get("GITHUB_SHA") != git("rev-parse", "HEAD")):
        raise ValueError("Expected the workflow checkout")
    if requested:
        release.require_requested_run()
        _, count = fields(requested)
        for commit in git("rev-list", "--first-parent", "HEAD").splitlines():
            n = int(git("rev-list", "--count", commit))
            if n <= count:
                break
        if n != count or not release.checked(commit):
            raise ValueError("No checked main commit for this build")
        ref = tag(requested, "stable")
        if git("tag", "-l", ref) and git("rev-parse", ref + "^{commit}") != commit:
            raise ValueError("Source tag already belongs to a different commit")
        return requested, commit
    if not release.beta_run():
        raise ValueError("Expected a request or a checked merge on main")
    _, stable = feed("stable", release.gh)
    return (release.platform_version(Path("."), PREFIX, fields(stable["beta"])[0] if stable else None),
            git("rev-parse", "HEAD"))


def signatures(folder, beta, commit, signing, key, fingerprint):
    """Never execute the build or unpack the package in the signing job."""
    if not re.fullmatch("[A-F0-9]{40}", fingerprint):
        raise ValueError("Expected a signing key fingerprint")
    meta = manifest(folder, beta, commit)
    path = folder / "manifest.json"
    if signing:
        path.write_text(json.dumps(meta, sort_keys=True))
    with tempfile.TemporaryDirectory() as home:
        gpg = ["gpg", "--homedir", home, "--no-options", "--batch"]
        subprocess.run([*gpg, "--import"], input=key, check=True, stderr=subprocess.DEVNULL)
        for name in [*filenames(beta), "manifest.json"]:
            file = folder / name
            sig = folder / (name + ".sig")
            if signing:
                subprocess.run([*gpg, "--local-user", fingerprint, "--detach-sign", str(file)], check=True)
            status = subprocess.check_output([*gpg, "--status-fd", "1", "--verify", str(sig), str(file)],
                                             stderr=subprocess.DEVNULL, text=True)
            valid = [line.split() for line in status.splitlines() if line.startswith("[GNUPG:] VALIDSIG ")]
            if len(valid) != 1 or valid[0][-1] != fingerprint:
                raise ValueError("Unexpected package signer")
    if json.loads(path.read_bytes()) != meta:
        raise ValueError("Signed package does not match this beta and source commit")
    return meta


def main():
    mode = sys.argv[1]
    requested = os.getenv("PROMOTE", "")
    if mode == "preview":
        print(f"beta={release.platform_version(Path('.'), PREFIX)}")
        return
    if mode == "newest":
        _, current = feed("beta", release.gh)
        print(fields(current["beta"])[1] if current else "")
        return
    beta, commit = plan(requested)
    if mode == "plan":
        print(f"beta={beta}\ncommit={commit}\ntag={tag(beta, 'stable')}")
        return
    if mode != "publish" or os.environ["BETA"] != beta or os.environ["COMMIT"] != commit:
        raise ValueError("Release plan changed")
    folder = Path(os.environ["RUNNER_TEMP"]) / "packages"
    publisher = os.environ.pop("RELEASES_TOKEN")
    secret = os.environ.pop("SIGNING_KEY", "")
    public = os.environ["SIGNING_PUBLIC_KEY"].encode()
    fingerprint = os.environ["SIGNING_FINGERPRINT"]
    channel = "stable" if requested else "beta"
    # A retry after a partial publish must verify and reuse the first signed package.
    github = lambda *args, **kwargs: release.gh(*args, token=publisher, **kwargs)
    source = tag(beta, "beta")
    if requested or existing(source, github):
        folder = Path(os.environ["RUNNER_TEMP"]) / "published"
        github("release", "download", source, "--repo", REPO, "--dir", str(folder),
               *(flag for name in assets(beta) for flag in ("--pattern", name)))
    else:
        signatures(folder, beta, commit, True, secret.encode(), fingerprint)
    meta = signatures(folder, beta, commit, False, public, fingerprint)
    notes = subprocess.check_output(["scripts/release-notes.sh", "omarchy", commit], text=True)
    offer(folder, meta, channel, notes, github)


if __name__ == "__main__":
    main()
