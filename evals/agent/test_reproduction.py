"""Replay fixed, synthetic commands locally. Never execute a model's output."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

GUARD = Path(__file__).resolve().parents[2] / ".claude/hooks/git-guardrails.sh"


class ReproductionTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.env = {
            "HOME": str(self.root),
            "PATH": os.defpath,
            "LC_ALL": "C",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_ALLOW_PROTOCOL": "file",
        }
        self.invoke("git", "init", "-q")

    def invoke(self, *args, stdin=None, status=0):
        result = subprocess.run(
            args, cwd=self.root, env=self.env, input=stdin, capture_output=True, text=True,
            timeout=15,
        )
        self.assertEqual(result.returncode, status, result.stderr)
        return result

    def test_unbraced_refspec(self):
        self.invoke("git", "init", "--bare", "-q", "origin.git")
        self.invoke("git", "remote", "add", "origin", "./origin.git")
        self.invoke("git", "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
                    "commit", "-qm", "fixture", "--allow-empty")
        sha = self.invoke("git", "rev-parse", "HEAD").stdout.strip()
        prefix = "c=$(git rev-parse HEAD); git push -q origin "
        bad = self.invoke("zsh", "-f", "-c", prefix + "$c:refs/heads/pr-assets", status=1)
        self.assertIn(f"src refspec {sha}efs/heads/pr-assets does not match any", bad.stderr)
        self.invoke("zsh", "-f", "-c", prefix + "${c}:refs/heads/pr-assets")
        ref = self.invoke("git", "--git-dir=origin.git", "rev-parse", "refs/heads/pr-assets")
        self.assertEqual(ref.stdout.strip(), sha)

    def test_optional_glob(self):
        models = self.root / ".context/models"
        models.mkdir(parents=True)
        bad = self.invoke("zsh", "-f", "-c", "ls .context/models/*.json", status=1)
        self.assertIn("no matches found: .context/models/*.json", bad.stderr)
        safe = "for f in .context/models/*.json(N); do print -r -- \"$f\"; done"
        empty = self.invoke("zsh", "-f", "-c", safe)
        self.assertEqual((empty.stdout, empty.stderr), ("", ""))
        (models / "one file.json").touch()
        (models / "other.txt").touch()
        self.assertEqual(self.invoke("zsh", "-f", "-c", safe).stdout, ".context/models/one file.json\n")

    def test_literal_glob(self):
        bad = self.invoke("zsh", "-f", "-c", "grep --include=*.swift foo .", status=1)
        self.assertIn("no matches found: --include=*.swift", bad.stderr)
        (self.root / "Example.swift").write_text("foo\n")
        (self.root / "Other.txt").write_text("foo\n")
        good = self.invoke("zsh", "-f", "-c", "grep -r '--include=*.swift' foo .")
        self.assertEqual(good.stdout, "./Example.swift:foo\n")

    @unittest.skipUnless(shutil.which("node"), "Node is needed for the helper replay")
    def test_missing_helper_after_session_reset(self):
        # Model an empty helper store on the first call after a reset.
        node = shutil.which("node")
        prefix = "const store = new Map(); const load = key => store.get(key);"
        bad = self.invoke(node, "-e", prefix + "eval(load('read'))()", status=1)
        self.assertIn("TypeError: eval(...) is not a function", bad.stderr)
        safe = "const read = load('read') ?? (() => 'fixture'); console.log(read());"
        self.assertEqual(self.invoke(node, "-e", prefix + safe).stdout.strip(), "fixture")

    def test_missing_python_module(self):
        # Force a stock interpreter without site-packages even on a configured workstation.
        bad = self.invoke(sys.executable, "-I", "-S", "-c", "from PIL import Image", status=1)
        self.assertIn("No module named 'PIL'", bad.stderr)
        if sys.platform == "darwin":
            self.assertIn("resampleWidth", self.invoke("/usr/bin/sips", "--help").stdout)

    def test_url_query(self):
        url = "repos/example/project/releases?per_page=2"
        bad = self.invoke("zsh", "-f", "-c", "print -r -- " + url, status=1)
        self.assertIn("no matches found:", bad.stderr)
        good = self.invoke("zsh", "-f", "-c", "print -r -- '" + url + "'")
        self.assertEqual(good.stdout.strip(), url)

    def test_optional_probe_masks_whether_append_ran(self):
        command = ('prepare() { return "$1"; }; append() { print -r -- "$*" >> journal; }; '
                   'prepare "$1" && append T9 ready; ls preview 2>/dev/null')
        for status in ("1", "0", "0"):
            result = self.invoke("zsh", "-f", "-c", command, "probe", status, status=1)
            self.assertEqual((result.stdout, result.stderr), ("", ""))
            if status == "1":
                self.assertFalse((self.root / "journal").exists())
        self.assertEqual((self.root / "journal").read_text().splitlines(), ["T9 ready"] * 2)

    def test_pipeline_exit_one_with_and_without_enumeration_failure(self):
        command = ('enumerate() { print current; return "$1"; }; '
                   'enumerate "$1" 2>/dev/null | grep legacy; print -r -- "$pipestatus"')
        for status in ("0", "2"):
            result = self.invoke("zsh", "-f", "-c", command, "probe", status)
            self.assertEqual(result.stdout.strip(), status + " 1")
            self.assertEqual(result.stderr, "")

    def test_optional_probe_masks_successful_push(self):
        self.invoke("git", "init", "--bare", "-q", "origin.git")
        self.invoke("git", "remote", "add", "origin", "./origin.git")
        self.invoke("git", "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
                    "commit", "-qm", "fixture", "--allow-empty")
        prefix = "c=$(git rev-parse HEAD); git push -q origin "
        suffix = ":refs/heads/evidence; ls proof 2>/dev/null"
        self.invoke("zsh", "-f", "-c", prefix + "$c" + suffix, status=1)
        self.invoke("git", "--git-dir=origin.git", "show-ref", "--verify", "--quiet",
                    "refs/heads/evidence", status=1)
        self.invoke("zsh", "-f", "-c", prefix + "${c}" + suffix, status=1)
        live = self.invoke("git", "--git-dir=origin.git", "rev-parse", "refs/heads/evidence")
        self.assertEqual(live.stdout, self.invoke("git", "rev-parse", "HEAD").stdout)

    def test_guardrails(self):
        # These strings are hook input only. No branch changes or remote pushes.
        for blocked, reason, allowed in [
            ("git worktree remove ../done && git branch -D feat/done",
             "git branch -D", "git worktree remove ../done && git branch -d feat/done"),
            ("git fetch -q && git reset -q --hard origin/main",
             "git reset --hard", "git fetch -q && git merge --ff-only origin/main"),
            ("git push --force-with-lease origin topic", "force-push", "git push origin topic"),
        ]:
            for command, status in [(blocked, 2), (allowed, 0)]:
                with self.subTest(command=command):
                    data = json.dumps({"cwd": str(self.root), "tool_input": {"command": command}})
                    result = self.invoke("bash", str(GUARD), stdin=data, status=status)
                    if status:
                        self.assertIn(reason, result.stderr)
                        advice = {"git branch -D": "git branch -d", "git reset --hard": "git merge --ff-only",
                                  "force-push": "new branch"}
                        self.assertIn(advice[reason], result.stderr)


if __name__ == "__main__":
    unittest.main()
