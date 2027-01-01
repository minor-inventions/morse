"""Publish signed Arch packages separately from Sparkle and GitHub Latest."""
import base64
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile

import beta_publish as release

PREFIX = "omarchy-v"
REPO = release.REPO
PACKAGES = "omarchy-packages"  # the release pacman downloads packages from, whatever their version
KEEP = 40  # packages it holds. Each one also stays in its own release.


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


def manifest(folder, beta, commit):
    if not re.fullmatch("[0-9a-f]{40}", commit):
        raise ValueError("Invalid source commit")
    return {"beta": beta, "commit": commit,
            "sha256": {name: release.digest(folder / name) for name in filenames(beta)}}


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


def offer(folder, meta, channel, notes, github=release.gh):
    """Publish once, from a draft that holds exactly these files. A rerun finishes what's left."""
    beta = meta["beta"]
    name = tag(beta, channel)
    version, build = fields(beta)
    files = [folder / f for f in assets(beta)]
    if channel == "stable":
        source = tag(beta, "beta")
        if not release.matches(release.existing(source, github), files, True):
            raise ValueError("Promotion requires the exact files of a published beta")
    betas, stables = published(github)
    out = (version, build) in betas if channel == "beta" else version in stables
    if not out:
        number = release.parse_version(version)
        if (any(release.parse_version(v) >= number for v in stables)
                or channel == "beta" and any(b >= build or release.parse_version(v) > number for v, b in betas)):
            raise ValueError("Omarchy already offers this version or newer")
    release.upload(github, name, "Morse for Omarchy " + name[len(PREFIX):], notes, files, prerelease=channel == "beta")


def order(package):
    """A package file's place in line, so nothing ever offers an older one."""
    version = re.fullmatch(r"morse-(\d+)\.(\d+)\.(\d+)\.(\d+)-1-x86_64\.pkg\.tar\.zst", package)
    if not version:
        raise ValueError(f"Unexpected package {package}")
    return tuple(map(int, version.groups()))


def offered(database):
    """The package a pacman database offers."""
    with tarfile.open(fileobj=io.BytesIO(database)) as entries:
        names = [entry.name.removesuffix("/desc") for entry in entries if entry.name.endswith("/desc")]
    if len(names) != 1:
        raise ValueError("Expected a database with one package")
    return names[0] + "-x86_64.pkg.tar.zst"


def database_path(channel):
    return f"omarchy/{channel}/morse.db"


def newest(github=release.gh):
    """The beta pacman offers, or None. Not the newest tag: a beta that was published but never
    reached pacman must ship when its run is tried again."""
    _, database = release.beta_feed(github, database_path("beta"))
    return order(offered(database))[3] if database else None


def stock(folder, beta, github):
    """Put the package where pacman downloads it. Never replaces one that's there."""
    package = filenames(beta)[0]
    files = [folder / package, folder / (package + ".sig")]
    found = release.existing(PACKAGES, github)
    if not found:
        github("release", "create", PACKAGES, "--repo", REPO, "--prerelease", "--title", "Morse packages for pacman",
               "--notes", "Omarchy's updates download from here. To get Morse, pick a version from the other releases.")
    elif found["draft"] or not found["prerelease"]:
        raise ValueError(f"{PACKAGES} must be a published prerelease, or nobody can download from it")
    assets = {a["name"]: a for a in found["assets"]} if found else {}
    for file in files:
        there = assets.get(file.name)
        if there and there["state"] == "uploaded":
            if there["digest"] != "sha256:" + release.digest(file):
                raise ValueError(f"{PACKAGES} already has a different {file.name}")
            continue
        if there:  # GitHub kept the name of an upload that failed
            github("release", "delete-asset", PACKAGES, file.name, "--repo", REPO, "--yes")
        github("release", "upload", PACKAGES, str(file), "--repo", REPO)


def tidy(github, keep):
    """GitHub allows 1,000 files in a release, so let go of old packages no channel offers.
    Computers can read a channel's last database for a few minutes more, so `keep` has its package."""
    found = release.existing(PACKAGES, github)
    if not found:
        return  # only just created, and not listed yet
    names = {a["name"] for a in found["assets"]}
    databases = [release.beta_feed(github, database_path(channel))[1] for channel in ("beta", "stable")]
    wanted = keep | {offered(database) for database in databases if database}
    packages = sorted({name.removesuffix(".sig") for name in names}, key=order)
    for package in packages[:-KEEP]:
        if package not in wanted:
            for name in {package, package + ".sig"} & names:
                github("release", "delete-asset", PACKAGES, name, "--repo", REPO, "--yes")


def deliver(folder, beta, channel, github=release.gh):
    """Offer a published package to everyone on this channel, through pacman. The package goes up
    before the database that names it, and the database is one file, so no update sees half of it."""
    package = filenames(beta)[0]
    database = (folder / "morse.db").read_bytes()
    if offered(database) != package:
        raise ValueError("The database offers a different package")
    path = database_path(channel)
    sha, current = release.beta_feed(github, path)
    previous = offered(current) if current else None
    if previous and order(previous) > order(package):
        return  # an old run again: this channel has moved on
    stock(folder, beta, github)
    if previous != package:
        advance(path, database, sha, f"Offer Morse {beta} to Omarchy {channel}", github)
    tidy(github, {package, previous})


def advance(path, database, sha, message, github):
    payload = dict(message=message, branch="main",
                   content=base64.b64encode(database).decode(), **({"sha": sha} if sha else {}))
    try:
        github("api", f"repos/{REPO}/contents/{path}", "--method", "PUT", "--input", "-", payload=payload)
    except subprocess.CalledProcessError:
        # It may have landed with only GitHub's answer lost. Otherwise run this again.
        if release.beta_feed(github, path)[1] != database:
            raise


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
        print(newest() or "")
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
    # GitHub can keep a file's name without its bytes when an upload fails.
    if found and {a["name"] for a in found["assets"] if a["state"] == "uploaded"} != set(assets(beta)):
        raise release.different(source)
    if requested or found:
        folder = Path(os.environ["RUNNER_TEMP"]) / "published"
        github("release", "download", source, "--repo", REPO, "--dir", str(folder),
               *(flag for name in assets(beta) for flag in ("--pattern", name)))
    else:
        signatures(folder, beta, commit, True, secret.encode(), fingerprint)
    meta = signatures(folder, beta, commit, False, public, fingerprint)
    notes = subprocess.check_output(["scripts/release-notes.sh", "omarchy", commit], text=True)
    offer(folder, meta, channel, notes, github)
    deliver(folder, beta, channel, github)


if __name__ == "__main__":
    main()
