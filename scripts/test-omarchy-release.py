"""Exercise release selection, staging and retries with an in-memory release repo."""
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import beta_publish as mac
import omarchy_release as linux


def database(package):
    """What repo-add writes for one package, as far as anything here reads it."""
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tar:
        entry = tarfile.TarInfo(package.removesuffix("-x86_64.pkg.tar.zst") + "/desc")
        tar.addfile(entry, io.BytesIO())
    return out.getvalue()


class Releases(unittest.TestCase):
    def test_version_and_tag_namespaces(self):
        tags = ["v0.4.2", "omarchy-v0.4.1", "omarchy-v0.4.2-beta.90"]
        self.assertEqual(mac.next_version("0.4.1", tags), "0.4.3")
        self.assertEqual(mac.next_version("0.4.1", tags, linux.PREFIX), "0.4.2")
        self.assertEqual(mac.next_version("0.5.0", tags, linux.PREFIX), "0.5.0")
        self.assertEqual(linux.tag("0.4.1-beta.695", "beta"), "omarchy-v0.4.1-beta.695")
        self.assertEqual(linux.tag("0.4.1-beta.695", "stable"), "omarchy-v0.4.1")
        for version in ["v1.0.0", "0.4.1", "0.4.1-development.23", "0.4.1-beta.0", "../../bad"]:
            with self.assertRaises(ValueError):
                linux.tag(version, "beta")

    def setUp(self):
        self.version = "0.4.1-beta.695"
        self.commit = "a" * 40
        self.uploads = {}
        self.drafts = set()
        self.lost = None  # a command GitHub carries out, but whose answer never arrives
        self.build(self.version)

    def github(self, *args, payload=None, token=None):
        if args[:2] == ("release", "create"):
            self.assertIn("--draft", args)
            self.assertEqual("--prerelease" in args, "-beta." in args[2])
            self.assertNotIn(args[2], self.uploads)
            self.uploads[args[2]] = {Path(x).name: Path(x).read_bytes() for x in args if x.startswith("/")}
            self.drafts.add(args[2])
            return b""
        self.assertEqual(args[0], "api")
        if self.lost == "refs":
            raise subprocess.CalledProcessError(1, "gh", stderr=b"HTTP 502")
        if "/releases" in args[1]:
            releases = [dict(id=n, tag_name=name, draft=name in self.drafts, prerelease="-beta." in name, assets=[
                            dict(name=k, state="uploaded" if v else "starter", digest="sha256:" + hashlib.sha256(v).hexdigest())
                            for k, v in files.items()]) for n, (name, files) in enumerate(self.uploads.items())]
            if "/releases?" in args[1]:
                return b"".join(json.dumps(release).encode() + b"\n" for release in releases)
            release = releases[int(args[1].rsplit("/", 1)[1])]
            if "PATCH" in args:
                self.assertIn("draft=false", args)
                self.assertIn("make_latest=false", args)
                self.drafts.remove(release["tag_name"])
                if self.lost == "publish":
                    self.lost = None
                    raise subprocess.CalledProcessError(1, "gh", stderr=b"HTTP 502")
            return json.dumps(release).encode()
        prefix = args[1].split("/git/matching-refs/tags/")[1]
        return json.dumps([{"ref": "refs/tags/" + t} for t in self.uploads
                           if t.startswith(prefix) and t not in self.drafts]).encode()

    def offer(self, channel):
        linux.offer(self.folder, self.meta, channel, "Changes", self.github)

    def test_promote_exact_bytes_and_retry(self):
        self.offer("beta")
        self.offer("stable")
        self.offer("stable")
        self.assertEqual(self.uploads["omarchy-v0.4.1"], self.uploads["omarchy-v" + self.version])
        self.assertEqual(linux.published(self.github), ({("0.4.1", 695)}, {"0.4.1"}))

    def test_refuse_replacement(self):
        self.offer("beta")
        self.uploads["omarchy-v" + self.version]["manifest.json"] = b"other"
        with self.assertRaises(ValueError):
            self.offer("beta")

    def build(self, version):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        for name in linux.filenames(version):
            (self.folder / name).write_bytes(name.encode())
        self.meta = linux.manifest(self.folder, version, self.commit)
        (self.folder / "manifest.json").write_text(json.dumps(self.meta))
        for name in [*linux.filenames(version), "manifest.json"]:
            (self.folder / (name + ".sig")).write_bytes(b"sig")

    def test_stable_closes_its_version_to_later_betas(self):
        self.offer("beta")
        self.offer("stable")
        self.build("0.4.1-beta.699")
        with self.assertRaisesRegex(ValueError, "or newer"):
            self.offer("beta")
        self.lost = "refs"  # a failed read isn't a free version
        with self.assertRaises(subprocess.CalledProcessError):
            self.offer("beta")
        self.assertNotIn("omarchy-v0.4.1-beta.699", self.uploads)

    def test_lost_publish_answer_keeps_the_release(self):
        for channel in ("beta", "stable"):
            self.lost = "publish"
            self.offer(channel)
        self.assertFalse(self.drafts)

    def test_draft_resumes_only_with_every_file(self):
        self.offer("beta")
        name = "omarchy-v0.4.1"
        complete = dict(self.uploads["omarchy-v" + self.version])
        self.uploads[name] = {"morse.db": complete["morse.db"]}
        self.drafts.add(name)
        with self.assertRaisesRegex(ValueError, "draft"):
            self.offer("stable")
        self.assertIn(name, self.drafts)
        self.uploads[name] = complete
        self.offer("stable")
        self.assertNotIn(name, self.drafts)

    def test_rebuild_over_an_incomplete_beta_draft_says_what_to_do(self):
        name = "omarchy-v" + self.version
        whole = {asset: b"x" for asset in linux.assets(self.version)}
        self.drafts.add(name)
        env = dict(RELEASES_TOKEN="token", SIGNING_KEY="key", BETA=self.version, COMMIT=self.commit, PROMOTE="",
                   RUNNER_TEMP=str(self.folder), SIGNING_PUBLIC_KEY="key", SIGNING_FINGERPRINT="A" * 40)
        with patch.dict(os.environ, env), patch.object(linux, "plan", return_value=(self.version, self.commit)), \
                patch.object(mac, "gh", self.github), patch("sys.argv", ["omarchy_release.py", "publish"]):
            # A file GitHub never received, and one it only reserved a name for.
            for files in ({"morse.db": b"db"}, whole | {"morse.db.sig": b""}):
                self.uploads[name] = files
                with patch.dict(os.environ, env), self.assertRaisesRegex(ValueError, "delete the draft"):
                    linux.main()

    def test_draft_beta_cannot_be_promoted(self):
        self.offer("beta")
        self.drafts.add("omarchy-v" + self.version)
        with self.assertRaises(ValueError):
            self.offer("stable")

    def test_old_promotion_can_run_again(self):
        # So its workflow can still add a source tag that failed.
        first = self.folder, self.meta
        self.offer("beta")
        self.offer("stable")
        self.build("0.4.2-beta.701")
        self.offer("beta")
        self.offer("stable")
        self.folder, self.meta = first
        self.offer("stable")
        self.uploads["omarchy-v0.4.1"]["morse.db"] = b"other"
        with self.assertRaises(ValueError):
            self.offer("stable")

    def test_planning_never_sees_the_publishing_secrets(self):
        seen = []

        def plan(requested):
            seen.append({"RELEASES_TOKEN", "SIGNING_KEY"} & set(os.environ))
            return self.version, self.commit

        env = dict(RELEASES_TOKEN="token", SIGNING_KEY="key", BETA="0.4.1-beta.1", COMMIT=self.commit)
        with patch.dict(os.environ, env), patch.object(linux, "plan", plan), \
                patch("sys.argv", ["omarchy_release.py", "publish"]), self.assertRaises(ValueError):
            linux.main()
        self.assertEqual(seen, [set()])

    def test_promotion_checks_the_original_commit_and_source_tag(self):
        # Use a real history with two different commits and a Mac tag on the newer one.
        git = lambda *args: subprocess.check_output(["git", "-C", str(self.folder), *args], text=True).strip()
        git("init", "-q", "-b", "main")
        for subject in ["tested beta", "later"]:
            git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false",
                "commit", "-qm", subject, "--allow-empty")
        head = git("rev-parse", "HEAD")
        original = git("rev-parse", "HEAD^")
        beta = "0.4.1-beta.1"
        git("-c", "tag.gpgSign=false", "tag", "v0.4.1", head)
        env = dict(GITHUB_ACTIONS="true", GITHUB_REPOSITORY="minor-inventions/morse",
                   GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_SHA=head)
        with patch.dict(os.environ, env), patch.object(linux, "git", git), patch.object(mac, "checked") as checked:
            checked.return_value = True
            self.assertEqual(linux.plan(beta), (beta, original))
            checked.assert_called_once_with(original)
            checked.return_value = False
            with self.assertRaises(ValueError):
                linux.plan(beta)
            checked.return_value = True
            git("-c", "tag.gpgSign=false", "tag", "omarchy-v0.4.1", head)
            with self.assertRaises(ValueError):
                linux.plan(beta)
            with patch.dict(os.environ, GITHUB_EVENT_NAME="push"):
                with self.assertRaises(ValueError):
                    linux.plan(beta)

    def test_promotion_requires_a_published_prerelease(self):
        with self.assertRaises(ValueError):
            self.offer("stable")
        self.assertFalse(self.uploads)

    def test_stale_build_does_not_publish(self):
        first = self.folder, self.meta
        self.build("0.4.1-beta.696")
        self.offer("beta")
        self.folder, self.meta = first
        with self.assertRaises(ValueError):
            self.offer("beta")
        self.assertEqual(len(self.uploads), 1)


class Repository(unittest.TestCase):
    """What pacman downloads: a release of packages, and a database file for each channel."""

    def setUp(self):
        self.packages = None  # {name: bytes}, once the release exists
        self.databases = {}
        self.release = {}
        self.calls = []
        self.lost = False

    def github(self, *args, payload=None, token=None):
        self.calls.append(args)
        if args[:2] == ("release", "create"):
            self.assertIn("--prerelease", args)  # never GitHub Latest
            self.packages = {}
            return b""
        if args[:2] == ("release", "upload"):
            file = Path(args[3])
            self.assertNotIn(file.name, self.packages)
            self.packages[file.name] = file.read_bytes()
            return b""
        if args[:2] == ("release", "delete-asset"):
            del self.packages[args[3]]
            return b""
        if "/releases?" in args[1]:
            if self.packages is None:
                return b""
            return json.dumps(dict(id=1, tag_name=linux.PACKAGES, **{"draft": False, "prerelease": True} | self.release, assets=[
                dict(name=k, state="uploaded" if v else "starter", digest="sha256:" + hashlib.sha256(v).hexdigest())
                for k, v in self.packages.items()])).encode()
        if "/git/trees/" in args[1]:
            return json.dumps({"tree": [dict(path=p, sha=hashlib.sha1(v).hexdigest())
                                        for p, v in self.databases.items()]}).encode()
        if "/git/blobs/" in args[1]:
            return next(v for v in self.databases.values() if hashlib.sha1(v).hexdigest() == args[1].rsplit("/", 1)[1])
        path = args[1].split("/contents/")[1]
        old = self.databases.get(path)
        self.assertEqual(payload.get("sha"), old and hashlib.sha1(old).hexdigest())
        new = base64.b64decode(payload["content"])
        self.assertIn(linux.offered(new), self.packages)  # never offered before it can be downloaded
        self.assertIn(linux.offered(new) + ".sig", self.packages)
        self.databases[path] = new
        if self.lost:
            raise subprocess.CalledProcessError(1, "gh")
        return b""

    def deliver(self, beta, channel="beta", content=b"package", database_for=None):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            package = linux.filenames(beta)[0]
            (folder / package).write_bytes(content)
            (folder / (package + ".sig")).write_bytes(b"sig")
            (folder / "morse.db").write_bytes(database(database_for or package))
            linux.deliver(folder, beta, channel, self.github)

    def offers(self, channel):
        return linux.offered(self.databases[f"omarchy/{channel}/morse.db"])

    def test_channels_move_separately_and_only_forward(self):
        self.deliver("0.4.1-beta.99")
        self.deliver("0.4.1-beta.100")  # a later build, though it sorts first as text
        self.deliver("0.4.1-beta.99", "stable")
        self.assertEqual(self.offers("beta"), "morse-0.4.1.100-1-x86_64.pkg.tar.zst")
        self.assertEqual(self.offers("stable"), "morse-0.4.1.99-1-x86_64.pkg.tar.zst")
        before = dict(self.databases)
        for beta in ("0.4.1-beta.99", "0.4.1-beta.100"):
            self.deliver(beta)
            self.assertEqual(self.databases, before)

    def test_never_replaces_a_package(self):
        self.deliver("0.4.1-beta.99")
        with self.assertRaisesRegex(ValueError, "different"):
            self.deliver("0.4.1-beta.99", "stable", b"other")
        self.assertNotIn("omarchy/stable/morse.db", self.databases)

    def test_finishes_an_interrupted_upload(self):
        name = linux.filenames("0.4.1-beta.99")[0]
        self.packages = {name: b"package", name + ".sig": b""}
        self.deliver("0.4.1-beta.99")
        self.assertEqual(self.packages[name + ".sig"], b"sig")

    def test_lost_answer_counts_only_if_it_landed(self):
        self.lost = True
        self.deliver("0.4.1-beta.99")
        self.assertEqual(self.offers("beta"), "morse-0.4.1.99-1-x86_64.pkg.tar.zst")
        github = self.github

        def refuses(*args, **kwargs):
            if "PUT" in args:
                raise subprocess.CalledProcessError(1, "gh")
            return github(*args, **kwargs)

        self.github = refuses
        with self.assertRaises(subprocess.CalledProcessError):
            self.deliver("0.4.1-beta.100")

    def test_keeps_recent_packages_and_any_still_offered(self):
        with patch.object(linux, "KEEP", 2):
            self.deliver("0.4.1-beta.98")
            self.deliver("0.4.1-beta.98", "stable")
            for build in range(99, 103):
                self.deliver(f"0.4.1-beta.{build}")
            builds = lambda: sorted(linux.order(n)[3] for n in self.packages if not n.endswith(".sig"))
            self.assertEqual(builds(), [98, 101, 102])
            # 99 was let go of, so it goes back up. Some still read the database that offers 98.
            self.deliver("0.4.1-beta.99", "stable")
            self.assertEqual(builds(), [98, 99, 101, 102])
            self.deliver("0.4.1-beta.103")
            self.assertEqual(builds(), [99, 102, 103])
        self.assertEqual(len(self.packages), 6)

    def test_retry_finishes_cleanup(self):
        github = self.github

        def refuses(*args, **kwargs):
            if "delete-asset" in args:
                raise subprocess.CalledProcessError(1, "gh")
            return github(*args, **kwargs)

        with patch.object(linux, "KEEP", 1):
            for build in (98, 99):
                self.deliver(f"0.4.1-beta.{build}")
            self.github = refuses
            with self.assertRaises(subprocess.CalledProcessError):
                self.deliver("0.4.1-beta.100")
            self.github = github
            self.deliver("0.4.1-beta.100")
        self.assertEqual(len(self.packages), 2)

    def test_a_beta_pacman_never_got_is_not_the_newest(self):
        self.assertIsNone(linux.newest(self.github))
        self.deliver("0.4.1-beta.99")
        github = self.github

        def refuses(*args, **kwargs):
            if "PUT" in args:
                raise subprocess.CalledProcessError(1, "gh")
            return github(*args, **kwargs)

        self.github = refuses
        with self.assertRaises(subprocess.CalledProcessError):
            self.deliver("0.4.1-beta.100")
        self.assertEqual(linux.newest(github), 99)

    def test_refuses_a_package_release_nobody_can_reach(self):
        self.packages = {}
        for wrong in ({"draft": True}, {"prerelease": False}):
            self.release = wrong
            with self.assertRaisesRegex(ValueError, "published prerelease"):
                self.deliver("0.4.1-beta.99")
        self.assertFalse(self.databases)

    def test_first_publish_before_github_lists_the_release(self):
        github = self.github
        self.github = lambda *a, **k: b"" if "/releases?" in a[1] else github(*a, **k)
        self.deliver("0.4.1-beta.99")
        self.assertEqual(self.offers("beta"), "morse-0.4.1.99-1-x86_64.pkg.tar.zst")

    def test_database_must_offer_this_package(self):
        with self.assertRaisesRegex(ValueError, "different package"):
            self.deliver("0.4.1-beta.99", database_for=linux.filenames("0.4.1-beta.98")[0])
        self.assertIsNone(self.packages)
        with self.assertRaises(ValueError):
            linux.order("morse-0.4.1-1-x86_64.pkg.tar.zst")
        with self.assertRaises(ValueError):
            linux.order("../morse-0.4.1.99-1-x86_64.pkg.tar.zst")


if __name__ == "__main__":
    unittest.main()
