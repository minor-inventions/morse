"""Exercise release selection, staging and retries with an in-memory release repo."""
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import beta_publish as mac
import omarchy_release as linux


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
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.version = "0.4.1-beta.695"
        self.commit = "a" * 40
        self.feeds = {}
        self.uploads = {}
        self.drafts = set()
        self.lost = None  # a command GitHub carries out, but whose answer never arrives
        for name in linux.filenames(self.version):
            (self.folder / name).write_bytes(name.encode())
        self.meta = linux.manifest(self.folder, self.version, self.commit)
        (self.folder / "manifest.json").write_text(json.dumps(self.meta))
        for name in [*linux.filenames(self.version), "manifest.json"]:
            (self.folder / (name + ".sig")).write_bytes(b"sig")

    def github(self, *args, payload=None, token=None):
        if args[:2] == ("release", "create"):
            self.assertIn("--draft", args)
            self.assertEqual("--prerelease" in args, "-beta." in args[2])
            self.assertNotIn(args[2], self.uploads)
            self.uploads[args[2]] = {Path(x).name: Path(x).read_bytes() for x in args if x.startswith("/")}
            self.drafts.add(args[2])
            return b""
        if args[:2] == ("release", "edit"):
            self.assertIn("--draft=false", args)
            self.assertIn("--latest=false", args)
            self.drafts.remove(args[2])
            if self.lost == "edit":
                self.lost = None
                raise subprocess.CalledProcessError(1, "gh", stderr=b"HTTP 502")
            return b""
        if args[:2] == ("release", "view"):
            if args[2] not in self.uploads:
                raise subprocess.CalledProcessError(1, "gh", stderr=b"release not found")
            return json.dumps(dict(isDraft=args[2] in self.drafts, isPrerelease="-beta." in args[2],
                assets=[dict(name=k, digest="sha256:" + hashlib.sha256(v).hexdigest())
                        for k, v in self.uploads[args[2]].items()])).encode()
        self.assertEqual(args[0], "api")
        if "/git/matching-refs/tags/" in args[1]:
            if self.lost == "refs":
                raise subprocess.CalledProcessError(1, "gh", stderr=b"HTTP 502")
            prefix = args[1].split("/tags/")[1]
            return json.dumps([{"ref": "refs/tags/" + t} for t in self.uploads
                               if t.startswith(prefix) and t not in self.drafts]).encode()
        if "/git/trees/" in args[1]:
            return json.dumps({"tree": [{"path": p, "sha": p} for p in self.feeds]}).encode()
        if "/git/blobs/" in args[1]:
            return self.feeds[args[1].split("/blobs/")[1]]
        path = args[1].split("/contents/")[1]
        self.assertIn(path, ("omarchy/beta.json", "omarchy/stable.json"))
        self.assertEqual(payload.get("sha"), path if path in self.feeds else None)
        self.feeds[path] = base64.b64decode(payload["content"])

    def offer(self, channel):
        linux.offer(self.folder, self.meta, channel, "Changes", self.github)

    def test_promote_exact_bytes_and_retry(self):
        self.offer("beta")
        self.offer("stable")
        self.offer("stable")
        self.assertEqual(self.uploads["omarchy-v0.4.1"], self.uploads["omarchy-v" + self.version])
        self.assertEqual(len(self.feeds), 2)
        self.assertEqual(json.loads(self.feeds["omarchy/stable.json"])["commit"], self.commit)

    def test_resume_after_feed_failure_and_refuse_replacement(self):
        self.offer("beta")
        self.feeds.clear()
        self.offer("beta")
        self.feeds.clear()
        self.uploads["omarchy-v" + self.version]["manifest.json"] = b"other"
        with self.assertRaises(ValueError):
            self.offer("beta")
        self.assertFalse(self.feeds)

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
        return self.folder, self.meta

    def test_interrupted_stable_blocks_new_betas_until_its_retry(self):
        promoted = self.folder, self.meta
        self.offer("beta")
        self.offer("stable")
        del self.feeds["omarchy/stable.json"]  # the release went out, its pointer didn't
        later = self.build("0.4.1-beta.699")
        with self.assertRaisesRegex(ValueError, "promotion again"):
            self.offer("beta")
        self.lost = "refs"  # a failed read isn't a free version
        with self.assertRaises(subprocess.CalledProcessError):
            self.offer("beta")
        self.assertNotIn("omarchy-v0.4.1-beta.699", self.uploads)
        self.lost = None
        self.folder, self.meta = promoted
        self.offer("stable")
        self.assertIn("omarchy/stable.json", self.feeds)

    def test_lost_publish_answer_keeps_the_release(self):
        for channel in ("beta", "stable"):
            self.lost = "edit"
            with self.assertRaises(subprocess.CalledProcessError):
                self.offer(channel)
            self.assertNotIn(f"omarchy/{channel}.json", self.feeds)
            self.offer(channel)
            self.assertIn(f"omarchy/{channel}.json", self.feeds)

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
        self.uploads[name] = {"morse.db": b"db"}
        self.drafts.add(name)
        env = dict(RELEASES_TOKEN="token", SIGNING_KEY="key", BETA=self.version, COMMIT=self.commit, PROMOTE="",
                   RUNNER_TEMP=str(self.folder), SIGNING_PUBLIC_KEY="key", SIGNING_FINGERPRINT="A" * 40)
        with patch.dict(os.environ, env), patch.object(linux, "plan", return_value=(self.version, self.commit)), \
                patch.object(mac, "gh", self.github), patch("sys.argv", ["omarchy_release.py", "publish"]), \
                self.assertRaisesRegex(ValueError, "delete the draft"):
            linux.main()

    def test_draft_beta_cannot_be_promoted(self):
        self.offer("beta")
        self.drafts.add("omarchy-v" + self.version)
        with self.assertRaises(ValueError):
            self.offer("stable")

    def test_old_promotion_rerun_keeps_the_newer_pointer(self):
        # So its workflow can still add a source tag that failed.
        first = self.folder, self.meta
        self.offer("beta")
        self.offer("stable")
        self.build("0.4.2-beta.701")
        self.offer("beta")
        self.offer("stable")
        pointer = self.feeds["omarchy/stable.json"]
        self.folder, self.meta = first
        self.offer("stable")
        self.assertEqual(self.feeds["omarchy/stable.json"], pointer)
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
        self.feeds["omarchy/beta.json"] = b'{"tag":"omarchy-v0.4.1-beta.696","beta":"0.4.1-beta.696"}'
        with self.assertRaises(ValueError):
            self.offer("beta")
        self.assertFalse(self.uploads)


if __name__ == "__main__":
    unittest.main()
