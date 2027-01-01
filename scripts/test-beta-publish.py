"""Use an in-memory GitHub substitute. No credentials or network."""
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import beta_publish as beta


def feed(build, channel="beta", short="0.4.0-beta.221"):
    return f"""<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel><item><sparkle:version>{build}</sparkle:version>
    <sparkle:channel>{channel}</sparkle:channel>
    <sparkle:shortVersionString>{short}</sparkle:shortVersionString>
    <enclosure url="https://github.com/minor-inventions/morse-releases/releases/download/v0.4.0-beta.221/Morse.dmg"
    length="3" sparkle:edSignature="test"/></item></channel></rss>""".encode()


class Releases:
    """The releases repo's releases. `lost` is a publish whose answer never arrives: True if it
    went through anyway, False if it didn't. `swap` changes the release's files as it publishes.
    `hidden` is how many lists still miss a new draft, and `orphan` a tag that lost its release."""

    def __init__(self, lost=None, swap=None, hidden=0, orphan=None):
        self.found, self.lost, self.swap, self.hidden, self.orphan = [], lost, swap, hidden, orphan

    def __call__(self, *args):
        """An answer, or None for anything that isn't about releases."""
        if args[:2] == ("release", "create"):
            assert "--draft" in args
            files = [Path(arg) for arg in args if arg.startswith("/")]
            self.found.append(dict(id=len(self.found) + 1, tag_name=args[2], draft=True,
                                   prerelease="--prerelease" in args, assets=[asset(f) for f in files]))
            return b""
        if "/git/matching-refs/tags/" in args[1]:
            tags = [r["tag_name"] for r in self.found if not r["draft"]] + [self.orphan]
            return json.dumps([{"ref": f"refs/tags/{tag}"} for tag in tags if tag]).encode()
        path = args[1].split(f"repos/{beta.REPO}/releases")
        if args[0] != "api" or len(path) != 2:
            return None
        if path[1].startswith("?"):
            assert "--paginate" in args
            if self.found and self.hidden:
                self.hidden -= 1
                return b""
            return b"".join(json.dumps(release).encode() + b"\n" for release in self.found)
        release, = [r for r in self.found if path[1] == f"/{r['id']}"]
        if "PATCH" in args:
            assert "draft=false" in args
            lost, self.lost = self.lost, None
            if lost is not False:
                release["draft"] = False
                release["assets"] = self.swap or release["assets"]
            if lost is not None:
                raise subprocess.CalledProcessError(1, "gh", b"", b"HTTP 502")
        return json.dumps(release).encode()


def asset(path):
    return dict(name=path.name, state="uploaded", digest="sha256:" + beta.digest(path))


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
        self.releases = Releases()
        self.queue_runs = b'["success"]'

    def run_beta(self, previous=None, stable="61", fail_upload=False, concurrent=None, released="0.3.6",
                 landed=None, unreadable=0, uploaded=()):
        changed = False
        self.releases.found = list(uploaded)

        def github(*args, payload=None, token=None):
            nonlocal changed, unreadable
            self.calls.append(args)
            if "/actions/workflows/checks.yml/runs" in args[1]:
                self.queue_query = (args, token)
                if self.queue_runs is None:
                    raise subprocess.CalledProcessError(1, "gh")
                return self.queue_runs
            if args[0:2] == ("release", "download"):
                return feed(stable, "", released)
            if args[0:2] == ("release", "create"):
                self.assertIn("--prerelease", args)
                if fail_upload:
                    raise RuntimeError("upload failed")
            if "PATCH" in args:
                self.assertIn("make_latest=false", args)
            if (answer := self.releases(*args)) is not None:
                return answer
            if "PUT" in args:
                self.assertEqual(base64.b64decode(payload["content"]), feed("221.1"))
                if concurrent and not changed:
                    changed = True
                    raise subprocess.CalledProcessError(1, "gh")
                self.assertEqual(payload.get("sha"), "other" if changed else ("old" if previous else None))
                return b"{}"
            if "/git/trees/" in args[1]:
                if changed and unreadable:
                    unreadable -= 1
                    raise subprocess.CalledProcessError(1, "gh")
                if changed and concurrent != previous:
                    return b'{"tree":[{"path":"beta/appcast.xml","sha":"other"}]}'
                return b'{"tree":[{"path":"beta/appcast.xml","sha":"old"}]}' if previous else b'{"tree":[]}'
            return (landed or feed(concurrent)) if changed else feed(previous)

        with patch.dict(os.environ, self.env, clear=True):
            beta.publish(self.folder, "0.4.0-beta.221", "221.1", github)

    def test_development_is_manual_and_isolated(self):
        name = "0.4.0-development.221"
        xml = feed("221.2", "development", name).replace(b"v0.4.0-beta.221", b"v0.4.0-development.221")
        (self.folder / "appcast.xml").write_bytes(xml)

        def github(*args, payload=None):
            self.calls.append(args)
            if "/git/trees/" in args[1]:
                return b'{"tree":[{"path":"beta/appcast.xml","sha":"beta"}]}'
            if args[:2] == ("release", "download"):
                return feed("220.1", "", "0.3.6")
            if args[:2] == ("release", "create"):
                self.assertIn("--prerelease", args)
                self.assertEqual(args[2], "v" + name)
            if "PATCH" in args:
                self.assertIn("make_latest=false", args)
            if (answer := self.releases(*args)) is not None:
                return answer
            self.assertEqual(args[1], f"repos/{beta.REPO}/contents/development/appcast.xml")
            self.assertNotIn("sha", payload)
            self.assertEqual(base64.b64decode(payload["content"]), xml)
            return b"{}"

        with patch.dict(os.environ, self.env, clear=True):
            with patch.dict(os.environ, GITHUB_EVENT_NAME="push"), self.assertRaises(ValueError):
                beta.publish(self.folder, name, "221.2", github, "development")
            with self.assertRaises(ValueError):
                beta.publish(self.folder, name, "221.2", github)
            with self.assertRaises(ValueError):
                beta.beta_fields(name)
            self.assertEqual(self.calls, [])
            beta.publish(self.folder, name, "221.2", github, "development")
            self.assertIn("PUT", self.calls[-1])

    def test_creates_prerelease_before_advancing_feed(self):
        for prev in [None, "220.1"]:
            self.run_beta(previous=prev)
            self.assertIn("PATCH", self.calls[-3])
            self.assertIn("PUT", self.calls[-1])

    def merged(self, commit="a" * 40):
        return {"GITHUB_EVENT_NAME": "push", "GITHUB_SHA": commit, "CHECKS_TOKEN": "job-token"}

    def test_a_request_or_a_merge_the_checks_passed_on_publishes(self):
        for env in [{"GITHUB_EVENT_NAME": "workflow_dispatch"}, self.merged()]:
            self.calls.clear()
            with patch.dict(self.env, env):
                self.run_beta()
            self.assertIn("PATCH", self.calls[-3])
        args, token = self.queue_query
        self.assertTrue(args[1].endswith(f"head_sha={'a' * 40}"))
        self.assertIn('.event == "merge_group" and (.head_branch | startswith("gh-readonly-queue/main/"))', args[-1])
        self.assertIn('.event == "push" and .head_branch == "main"', args[-1])
        self.assertEqual(token, "job-token")

    def test_checked_waits_for_a_run_still_finishing(self):
        def github(*answers):
            answers = iter(answers)
            return lambda *args, token=None: next(answers)
        waits = []
        for answers, passed in [([b'["success"]'], True), ([b'[]'], False), ([b'["failure", "cancelled"]'], False),
                                ([b'[null]', b'[null, "failure"]', b'["success", "failure"]'], True),
                                ([b'[null]', b'["failure"]'], False)]:
            self.assertEqual(beta.checked("a" * 40, github(*answers), wait=waits.append), passed)
        self.assertEqual(waits, [10] * 3)
        with self.assertRaises(TimeoutError):
            beta.checked("a" * 40, lambda *args, token=None: b"[null]", wait=waits.append)

    def test_only_merges_the_checks_passed_on_publish(self):
        for runs, error in [(b'["failure"]\n', ValueError), (None, subprocess.CalledProcessError)]:
            self.queue_runs = runs
            with patch.dict(self.env, self.merged()), self.assertRaises(error):
                self.run_beta()
            self.assertFalse(any("create" in call or "PUT" in call for call in self.calls))
        self.calls.clear()
        for env in [self.merged("not-a-commit"), self.merged(""), {"GITHUB_EVENT_NAME": "workflow_run"},
                    dict(self.merged(), GITHUB_REF="refs/heads/feature"),
                    dict(self.merged(), GITHUB_REPOSITORY="fork/morse")]:
            with patch.dict(self.env, env), self.assertRaises(ValueError):
                self.run_beta()
        self.assertFalse(self.calls)

    def test_checked_tells_not_passed_from_github_not_answering(self):
        gh = self.folder / "gh"
        script = Path(__file__).with_name("beta_publish.py")
        for answer, code in [("echo '[\"success\"]'", 0), ("echo '[]'", 3), ("exit 1", 1)]:
            gh.write_text(f"#!/bin/sh\n{answer}\n")
            gh.chmod(0o755)
            run = subprocess.run(["python3", script, "checked", "a" * 40], capture_output=True,
                                 env=dict(os.environ, PATH=f"{self.folder}:{os.environ['PATH']}"))
            self.assertEqual(run.returncode, code, answer)

    def test_newest_reads_the_feed_testers_see(self):
        def github(tree, blob=None):
            return lambda *args, payload=None: tree if "/git/trees/" in args[1] else blob
        self.assertEqual(beta.newest(github(b'{"tree":[{"path":"beta/appcast.xml","sha":"x"}]}', feed("264.1"))), 264)
        self.assertIsNone(beta.newest(github(b'{"tree":[]}')))
        with self.assertRaises(ValueError):
            beta.newest(github(b'{"tree":[],"truncated":true}'))

    def test_betas_move_past_a_released_version_by_themselves(self):
        for marketing, tags, expected in [
                ("0.4.0", [], "0.4.0"), ("0.4.0", ["v0.3.6", "BASE"], "0.4.0"),
                ("0.4.0", ["v0.4.0", "v0.3.6"], "0.4.1"), ("0.4.0", ["v0.4.1", "v0.4.0"], "0.4.2"),
                ("0.5.0", ["v0.4.2"], "0.5.0"), ("0.4.0", ["v0.10.0", "v0.9.1"], "0.10.1")]:
            self.assertEqual(beta.next_version(marketing, tags), expected)

    def test_other_events_and_wrong_refs_cannot_publish(self):
        for key, value in [("GITHUB_EVENT_NAME", "pull_request_target"),
                           ("GITHUB_EVENT_NAME", "pull_request"),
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

    def test_a_failed_feed_update_preserves_the_published_tag(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_beta(previous="219.1", concurrent="219.1")
        self.assertFalse(any("delete" in call for call in self.calls))
        self.calls.clear()
        self.run_beta()
        self.assertFalse(any("delete" in call for call in self.calls))

    def test_a_feed_update_that_landed_but_reported_an_error_keeps_the_release(self):
        for previous in [None, "219.1"]:
            self.calls.clear()
            self.run_beta(previous=previous, concurrent="221.1")
            self.assertEqual(sum("PUT" in call for call in self.calls), 1)
            self.assertFalse(any("delete" in call for call in self.calls))

    def test_a_release_testers_may_be_offered_is_never_taken_down(self):
        # The update landed, but GitHub fails the first read after it, or every one.
        for unreadable in [1, 9]:
            self.calls.clear()
            with self.assertRaises(subprocess.CalledProcessError):
                self.run_beta(previous="219.1", concurrent="221.1", unreadable=unreadable)
            self.assertFalse(any("delete" in call for call in self.calls))

    def test_the_same_build_from_another_run_is_not_this_ones_success(self):
        other = feed("221.1").replace(b'edSignature="test"', b'edSignature="other"')
        with self.assertRaises(ValueError):
            self.run_beta(previous="219.1", concurrent="221.1", landed=other)

    def test_next_beta_moves_past_the_stable_feed_without_its_tag(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            (root / "VERSION").write_text('0.4.0\n')
            git = lambda *args: subprocess.run(["git", "-C", str(root), *args], check=True, capture_output=True)
            git("init", "-q")
            git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "--allow-empty", "-m", "x")
            self.assertEqual(beta.beta_version(root, feed("61", "", "0.3.6")), "0.4.0-beta.1")
            self.assertEqual(beta.beta_version(root, feed("264.1", "", "0.4.0")), "0.4.1-beta.1")
            with self.assertRaises(ValueError):
                beta.beta_version(root, feed("264.1", "", "0.4.0-beta.264"))

    def test_a_stable_release_of_this_version_stops_its_beta(self):
        # Stable 0.4.0 came out from an older beta while this one built.
        for released in ["0.4.0", "0.4.1", "1.0.0", "0.4.0-beta.1"]:
            with self.assertRaises(ValueError):
                self.run_beta(released=released)
        self.assertFalse(any("create" in call or "PUT" in call for call in self.calls))
        self.run_beta(released="0.3.9")
        self.assertIn("PATCH", self.calls[-3])

    def test_a_lost_publish_answer_never_loses_or_offers_the_wrong_release(self):
        self.releases.lost = True
        self.run_beta()
        self.assertIn("PUT", self.calls[-1])
        self.calls.clear()
        self.releases.lost = False
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_beta()
        self.assertFalse(any("PUT" in call or "delete" in call for call in self.calls))

    def earlier(self, **changes):
        """This build's release from an earlier run, complete unless told otherwise."""
        return dict(id=9, tag_name="v0.4.0-beta.221", draft=True, prerelease=True,
                    assets=[asset(self.folder / name) for name in ("Morse.dmg", "appcast.xml")]) | changes

    def rebuilt(self):
        """The same names and sizes, with another DMG."""
        dmg, xml = self.earlier()["assets"]
        return [dict(dmg, digest="sha256:other"), xml]

    def test_a_rebuild_never_replaces_or_offers_an_earlier_upload(self):
        for draft in (True, False):
            self.calls.clear()
            with self.assertRaisesRegex(ValueError, "delete the draft"):
                self.run_beta(uploaded=[self.earlier(draft=draft, assets=self.rebuilt())])
            self.assertFalse(any(word in call for call in self.calls for word in ("create", "PATCH", "PUT")))
            self.calls.clear()
            self.run_beta(uploaded=[self.earlier(draft=draft)])  # the same files finish
            self.assertEqual(any("PATCH" in call for call in self.calls), draft)
            self.assertIn("PUT", self.calls[-1])

    def test_different_live_files_never_reach_the_feed(self):
        for lost in (None, True):
            self.calls.clear()
            self.releases = Releases(lost=lost, swap=self.rebuilt())
            with self.assertRaisesRegex(ValueError, "its files differ"):
                self.run_beta()
            self.assertFalse(any("PUT" in call for call in self.calls))

    def test_two_drafts_of_one_build_stop_the_run(self):
        self.calls.clear()
        with self.assertRaisesRegex(ValueError, "More than one draft"):
            self.run_beta(uploaded=[self.earlier(), self.earlier(id=8, assets=self.rebuilt())])
        self.assertFalse(any(word in call for call in self.calls for word in ("create", "PATCH", "PUT")))

    def test_waits_for_a_new_draft_to_show_up(self):
        self.releases = Releases(hidden=2)
        with patch.object(beta.time, "sleep") as sleep:
            self.run_beta()
        self.assertEqual(sleep.call_count, 3)
        self.assertEqual(sum("create" in call for call in self.calls), 1)

    def test_a_tag_that_lost_its_release_is_never_reused(self):
        self.calls.clear()
        self.releases = Releases(orphan="v0.4.0-beta.221")
        with self.assertRaisesRegex(ValueError, "lost its release"):
            self.run_beta()
        self.assertFalse(any(word in call for call in self.calls for word in ("create", "PATCH", "PUT")))

    def test_failed_upload_leaves_feed_alone(self):
        with self.assertRaises(RuntimeError):
            self.run_beta(fail_upload=True)
        self.assertFalse(any("PUT" in call for call in self.calls))


BETA = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel><title>Morse</title><item>
        <title>Morse 0.4.0-beta.221</title>
        <sparkle:version>221.1</sparkle:version>
        <sparkle:shortVersionString>0.4.0-beta.221</sparkle:shortVersionString>
        <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
        <sparkle:channel>beta</sparkle:channel>
        <enclosure url="https://github.com/minor-inventions/morse-releases/releases/download/v0.4.0-beta.221/Morse.dmg"
            type="application/octet-stream" sparkle:edSignature="c2ln" length="3"/>
    </item></channel>
</rss>
""".encode()


class Stable(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        (self.folder / "Morse.dmg").write_bytes(b"dmg")
        (self.folder / "appcast.xml").write_bytes(beta.stable_feed(BETA, "0.4.0", "Faster.\n- Fixes <b>paste</b>"))
        self.env = dict(GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
                        GITHUB_REPOSITORY="minor-inventions/morse")
        self.calls = []
        self.releases = Releases()

    def test_version_comes_from_the_beta(self):
        self.assertEqual(beta.beta_fields("0.4.0-beta.221"), ("0.4.0", "221.1"))
        for name in ["0.4.0", "0.4.0-beta.0", "0.4.0-rc.1", "v0.4.0-beta.1"]:
            with self.assertRaises(ValueError):
                beta.beta_fields(name)

    def test_feed_keeps_the_beta_download_and_drops_the_channel(self):
        xml = beta.validate_stable(self.folder, "0.4.0", "221.1")
        item = beta.ET.fromstring(xml).find("./channel/item")
        enclosure = item.find("enclosure")
        self.assertIsNone(item.find(beta.SPARKLE + "channel"))
        self.assertEqual(enclosure.get(beta.SPARKLE + "edSignature"), "c2ln")
        self.assertEqual(enclosure.get("url"),
                         "https://github.com/minor-inventions/morse-releases/releases/download/v0.4.0/Morse.dmg")
        self.assertEqual(item.findtext(beta.SPARKLE + "minimumSystemVersion"), "15.0")
        # Notes are escaped, never markup.
        self.assertIn("<li>Fixes &lt;b&gt;paste&lt;/b&gt;</li>", item.findtext("description"))
        self.assertEqual(beta.describe("Shared\n- both\n\nMac\n- one\n- two"),
                         "<description><![CDATA[<p>Shared</p><ul><li>both</li></ul>"
                         "<p>Mac</p><ul><li>one</li><li>two</li></ul>]]></description>")
        self.assertNotIn("<description>", beta.stable_feed(BETA, "0.4.0", "\n").decode())

    def test_feed_for_another_version_or_build_fails(self):
        for version, build in [("0.4.1", "221.1"), ("0.4.0", "222.1")]:
            with self.assertRaises(ValueError):
                beta.validate_stable(self.folder, version, build)
        (self.folder / "Morse.dmg").write_bytes(b"other dmg")
        with self.assertRaises(ValueError):
            beta.validate_stable(self.folder, "0.4.0", "221.1")

    def run_promote(self, published=None, stable="61", release=None, error=None):
        out = self.folder / "appcast.xml"
        self.releases.found = []
        if published is not None:
            self.releases.found = [dict(id=1, tag_name="v0.4.0", draft=False, prerelease=False, assets=[
                asset(self.folder / "Morse.dmg"), asset(out)]) | (release or {})]

        def github(*args, payload=None):
            self.calls.append(args)
            if error and "/releases?" in args[1]:
                raise subprocess.CalledProcessError(1, "gh", b"", error)
            if args[:3] == ("release", "download", "v0.4.0"):
                return out.read_bytes() if published == "same" else published
            if args[:2] == ("release", "download"):
                return feed(stable, "")
            if args[:2] == ("release", "create"):
                self.assertNotIn("--prerelease", args)
            if "PATCH" in args:
                self.assertIn("make_latest=true", args)
            return self.releases(*args)

        with patch.dict(os.environ, self.env, clear=True):
            beta.promote(self.folder, "0.4.0", "221.1", "- Faster", github)

    def test_publishes_as_latest(self):
        self.run_promote()
        release, = self.releases.found
        self.assertEqual((release["tag_name"], release["draft"]), ("v0.4.0", False))

    def test_a_lost_publish_answer_keeps_the_release(self):
        self.releases.lost = True
        self.run_promote()
        self.assertFalse(self.releases.found[0]["draft"])

    def test_different_live_files_fail_the_promotion(self):
        for lost in (None, True):
            swap = [dict(asset(self.folder / "Morse.dmg"), digest="sha256:other"), asset(self.folder / "appcast.xml")]
            self.releases = Releases(lost=lost, swap=swap)
            with self.assertRaisesRegex(ValueError, "its files differ"):
                self.run_promote()
            with self.assertRaisesRegex(ValueError, "not as these files"):  # and so does running it again
                self.run_promote("same", release=dict(assets=swap))

    def test_rerun_after_publishing_changes_nothing(self):
        # A later run writes another date into its feed; the release is still the same.
        self.run_promote(published=beta.stable_feed(BETA, "0.4.0", "Other notes"))
        self.assertFalse(any("create" in call for call in self.calls))

    def test_older_or_conflicting_releases_fail_closed(self):
        other_build = BETA.replace(b"221.1", b"220.1")
        other_signature = BETA.replace(b'edSignature="c2ln"', b'edSignature="b3RoZXI="')
        for published, stable in [(beta.stable_feed(other_build, "0.4.0", ""), "61"),
                                  (beta.stable_feed(other_signature, "0.4.0", ""), "61"),
                                  (feed("221.1"), "61"), (None, "221.1"), (None, "230.1")]:
            with self.assertRaises(ValueError):
                self.run_promote(published, stable)
        # Same feed, but the release is missing its DMG, has another one, or isn't final.
        for release in [dict(assets=[]),
                        dict(assets=[dict(name="Morse.dmg", digest="sha256:other")]),
                        dict(prerelease=True),
                        dict(draft=True, assets=[asset(self.folder / "Morse.dmg")])]:
            with self.assertRaises(ValueError):
                self.run_promote("same", release=release)
        # A failed read is not an absent release.
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_promote(error=b"HTTP 401: Bad credentials")
        for event in ["push", "workflow_run"]:
            with patch.dict(self.env, {"GITHUB_EVENT_NAME": event}), self.assertRaises(ValueError):
                self.run_promote()
        self.assertFalse(any("create" in call for call in self.calls))


if __name__ == "__main__":
    unittest.main()
