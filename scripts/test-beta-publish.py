"""Use an in-memory GitHub substitute. No credentials or network."""
import base64
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import beta_publish as beta


def feed(build, channel="beta"):
    return f"""<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel><item><sparkle:version>{build}</sparkle:version>
    <sparkle:channel>{channel}</sparkle:channel>
    <sparkle:shortVersionString>0.4.0-beta.221</sparkle:shortVersionString>
    <enclosure url="https://github.com/minor-inventions/morse-releases/releases/download/v0.4.0-beta.221/Morse.dmg"
    length="3" sparkle:edSignature="test"/></item></channel></rss>""".encode()


class Publication(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        (self.folder / "Morse.dmg").write_bytes(b"dmg")
        (self.folder / "appcast.xml").write_bytes(feed("221.1"))
        self.env = dict(GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
                        GITHUB_REPOSITORY="minor-inventions/morse")
        self.calls = []

    def run_beta(self, previous=None, stable="61", fail_upload=False, concurrent=None):
        changed = False
        def github(*args, payload=None):
            nonlocal changed
            self.calls.append(args)
            if args[0:2] == ("release", "download"):
                return feed(stable, "")
            if args[0:2] == ("release", "create"):
                self.assertIn("--prerelease", args)
                self.assertIn("--latest=false", args)
                if fail_upload:
                    raise RuntimeError("upload failed")
                return b""
            if "PUT" in args:
                self.assertEqual(base64.b64decode(payload["content"]), feed("221.1"))
                if concurrent and not changed:
                    changed = True
                    raise subprocess.CalledProcessError(1, "gh")
                self.assertEqual(payload.get("sha"), "other" if changed else ("old" if previous else None))
                return b"{}"
            if "/git/trees/" in args[1]:
                if changed and concurrent != previous:
                    return b'{"tree":[{"path":"beta/appcast.xml","sha":"other"}]}'
                return b'{"tree":[{"path":"beta/appcast.xml","sha":"old"}]}' if previous else b'{"tree":[]}'
            return feed(concurrent if changed else previous)

        with patch.dict(os.environ, self.env, clear=True):
            beta.publish(self.folder, "0.4.0-beta.221", "221.1", github)

    def test_creates_prerelease_before_advancing_feed(self):
        for prev in [None, "220.1"]:
            self.run_beta(previous=prev)
            self.assertEqual(self.calls[-2][:2], ("release", "create"))
            self.assertIn("PUT", self.calls[-1])

    def test_pushes_and_wrong_refs_cannot_publish(self):
        for key, value in [("GITHUB_EVENT_NAME", "push"), ("GITHUB_EVENT_NAME", "pull_request_target"),
                           ("GITHUB_REF", "refs/heads/other"), ("GITHUB_REPOSITORY", "other/morse")]:
            with patch.dict(self.env, {key: value}), self.assertRaises(ValueError):
                self.run_beta()
        self.assertFalse(self.calls)

    def test_stale_jobs_and_stable_items_fail_closed(self):
        for prev, stable in [("222.1", "61"), ("221.1", "61"), (None, "221.99"),
                             (None, "221.1"), (None, "1.-2")]:
            with self.assertRaises(ValueError):
                self.run_beta(prev, stable)
        (self.folder / "appcast.xml").write_bytes(feed("221.1", ""))
        with self.assertRaises(ValueError):
            self.run_beta()
        self.assertFalse(any("create" in call or "PUT" in call for call in self.calls))

    def test_conflict_rechecks_the_other_build_without_reuploading(self):
        self.run_beta(concurrent="220.1")
        self.assertEqual(sum("PUT" in args for args in self.calls), 2)
        self.assertEqual(sum("create" in args for args in self.calls), 1)
        # A newer build wins. An unchanged feed means this wasn't a conflict.
        for current, error in [("222.1", ValueError), ("219.1", subprocess.CalledProcessError)]:
            self.calls.clear()
            with self.assertRaises(error):
                self.run_beta(previous="219.1", concurrent=current)
            self.assertEqual(sum("PUT" in args for args in self.calls), 1)

    def test_failed_upload_leaves_feed_alone(self):
        with self.assertRaises(RuntimeError):
            self.run_beta(fail_upload=True)
        self.assertFalse(any("PUT" in call for call in self.calls))


if __name__ == "__main__":
    unittest.main()
