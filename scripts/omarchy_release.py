"""Publish signed Arch packages separately from Sparkle and GitHub Latest."""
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


def published(github):
    """What's out, from its tags: {(version, build)} of the betas and the stable versions.
    Drafts have no tag. A failed read raises; it never looks like nothing is out."""
    refs = json.loads(github("api", f"repos/{REPO}/git/matching-refs/tags/{PREFIX}"))
    names = [ref["ref"].removeprefix("refs/tags/" + PREFIX) for ref in refs]
    return ({fields(name) for name in names if "-beta." in name},
            {name for name in names if "-beta." not in name})


def assets(beta):
    for name in [*filenames(beta), "manifest.json"]:
        yield name
        yield name + ".sig"


def matches(found, files, prerelease, draft=False):
    return (bool(found) and found["isDraft"] in (False, draft) and found["isPrerelease"] == prerelease
            and {a["name"]: a.get("digest") for a in found["assets"]}
            == {p.name: "sha256:" + digest(p) for p in files})


def different(name):
    return ValueError(f"Refusing to replace {name}: its files differ. If it is an unfinished draft, "
                      "delete the draft and run this again. Never delete a published release")


def offer(folder, meta, channel, notes, github=release.gh):
    """Publish once, from a draft that holds exactly these files. A rerun finishes what's left."""
    beta = meta["beta"]
    name = tag(beta, channel)
    version, build = fields(beta)
    files = [folder / f for f in assets(beta)]
    if channel == "stable":
        source = tag(beta, "beta")
        if not matches(release.existing(source, github), files, True):
            raise ValueError("Promotion requires the exact files of a published beta")
    betas, stables = published(github)
    out = (version, build) in betas if channel == "beta" else version in stables
    if not out:
        number = release.parse_version(version)
        if (any(release.parse_version(v) >= number for v in stables)
                or channel == "beta" and any(b >= build or release.parse_version(v) > number for v, b in betas)):
            raise ValueError("Omarchy already offers this version or newer")
    found = release.existing(name, github)
    if not out and found is None:
        # As a draft first: when `gh release create` loses the answer to its last step, it deletes
        # the release, even one that went live.
        github("release", "create", name, "--repo", REPO, "--draft",
               *(["--prerelease"] if channel == "beta" else []),
               "--title", "Morse for Omarchy " + name[len(PREFIX):], "--notes", notes or name,
               *map(str, files))
        found = release.existing(name, github)
    if not matches(found, files, channel == "beta", draft=True):
        raise different(name)
    if found["isDraft"]:
        github("release", "edit", name, "--repo", REPO, "--draft=false", "--latest=false")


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
    _, stables = published(release.gh)
    return (release.platform_version(Path("."), PREFIX, max(stables, key=release.parse_version, default=None)),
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
    # Out of the environment before anything runs, so only what needs a secret gets it.
    publisher = os.environ.pop("RELEASES_TOKEN", "")
    secret = os.environ.pop("SIGNING_KEY", "")
    if mode == "preview":
        print(f"beta={release.platform_version(Path('.'), PREFIX)}")
        return
    if mode == "newest":
        betas, _ = published(release.gh)
        print(max((build for _, build in betas), default=""))
        return
    beta, commit = plan(requested)
    if mode == "plan":
        print(f"beta={beta}\ncommit={commit}\ntag={tag(beta, 'stable')}")
        return
    if mode != "publish" or os.environ["BETA"] != beta or os.environ["COMMIT"] != commit:
        raise ValueError("Release plan changed")
    folder = Path(os.environ["RUNNER_TEMP"]) / "packages"
    public = os.environ["SIGNING_PUBLIC_KEY"].encode()
    fingerprint = os.environ["SIGNING_FINGERPRINT"]
    channel = "stable" if requested else "beta"
    # A retry after a partial publish must verify and reuse the first signed package.
    github = lambda *args, **kwargs: release.gh(*args, token=publisher, **kwargs)
    source = tag(beta, "beta")
    found = release.existing(source, github)
    if found and {a["name"] for a in found["assets"]} != set(assets(beta)):
        raise different(source)
    if requested or found:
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
