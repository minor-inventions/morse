"""Exercise the README checks in an isolated example project."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import check_readme as check

TEMPLATE = check.read(".github/pull_request_template.md")
README = """## Install
macOS 15 or later
[Download](https://github.com/example/releases/releases/latest/download/Morse.dmg)
just test
"""


class ReadmeTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(folder.name)
        Path("scripts").mkdir()
        Path("README.md").write_text(README)
        Path("project.yml").write_text('  deploymentTarget:\n    macOS: "15.0"')
        Path("scripts/release.sh").write_text('RELEASES_REPO="example/releases"')
        Path("justfile").write_text("test *args:\n")

    def test_links(self):
        Path("guide.md").write_text("## First steps")
        markdown = """[intro](#install) [guide](guide.md#first-steps)
        <a href="https://example.invalid">external</a>
        <source srcset="dark.png"><img src="light.png">
        [gone](guide.md#retired) [bad](absent.md)"""
        self.assertEqual(
            list(check.check_links(markdown)),
            [
                "Missing local target: dark.png",
                "Missing local target: light.png",
                "Missing heading: guide.md#retired",
                "Missing local target: absent.md",
            ],
        )

    def test_install_drift(self):
        self.assertFalse(list(check.check_install(README)))
        for old, new, error in [
            ("macOS 15", "macOS 150", "minimum"),
            ("releases/latest/download", "releases/download/v0", "stable download"),
            ("just test", "just missing", "recipe"),
        ]:
            with self.subTest(old=old):
                failures = list(check.check_install(README.replace(old, new)))
                self.assertTrue(any(error in text for text in failures), failures)

    def test_template_is_not_an_explanation(self):
        for path in [
            "App/Pill.swift",
            "Packages/MorseKit/Sources/New/Feature.swift",
            "Packages/MorseShared/Sources/Shared.swift",
            "docs/guide.md",
            "project.yml",
            "scripts/release.sh",
            "justfile",
        ]:
            with self.subTest(path=path):
                self.assertTrue(list(check.check_review([path], TEMPLATE)))
                self.assertFalse(list(check.check_review([path, "README.md"], None)))

    def test_unrelated_changes(self):
        paths = ["Packages/MorseKit/Tests/Example.swift", "docs/research/experiment.md"]
        self.assertFalse(list(check.check_review(paths, None)))

    def test_pr_rename_and_description_edit(self):
        def git(*args):
            return subprocess.check_output(
                [
                    "git",
                    "-c",
                    "user.name=test",
                    "-c",
                    "user.email=test@example.invalid",
                    "-c",
                    "commit.gpgsign=false",
                    *args,
                ],
                text=True,
            ).strip()

        git("init", "-q")
        Path("App").mkdir()
        Path("App/Old.swift").write_text("Old feature")
        git("add", "App")
        git("commit", "-qm", "base")
        base = git("rev-parse", "HEAD")
        git("mv", "App/Old.swift", "archived.txt")
        git("commit", "-qm", "move out of app")
        pr = {"base": {"sha": base}, "head": {"sha": git("rev-parse", "HEAD")}}
        for body, expected in [
            (None, 1),
            ("README unchanged because ", 1),
            ("## Docs\r\nREADME unchanged because the file was unused.", 0),
        ]:
            pr["body"] = body
            Path("event.json").write_text(json.dumps({"pull_request": pr}))
            result = subprocess.run(
                [sys.executable, check.__file__, "--pr"],
                env={**os.environ, "GITHUB_EVENT_PATH": "event.json"},
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(result.returncode, expected, result.stderr)
            if expected:
                self.assertIn("README unchanged because", result.stderr)


if __name__ == "__main__":
    unittest.main()
