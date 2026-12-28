"""Exercise the hook with inert commands and synthetic checkout paths."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

HOOK = Path(__file__).resolve().parents[1] / ".claude/hooks/git-guardrails.sh"


class Guardrails(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "linked checkout"
        self.main = Path(tmp.name) / "main checkout"
        self.root.mkdir()
        self.main.mkdir()
        stub = Path(tmp.name) / "git"
        stub.write_text("""#!/bin/sh
case "$2" in
    --show-toplevel) echo "$PWD" ;;
    --path-format=absolute) echo "$MAIN/.git" ;;
    *) exit 1 ;;
esac
""")
        stub.chmod(0o755)
        self.env = dict(os.environ, PATH=tmp.name + os.pathsep + os.environ["PATH"],
                        MAIN=str(self.main))

    def check(self, expected, command=None, *, payload=None):
        if payload is None:
            payload = json.dumps({"cwd": str(self.root), "tool_input": {"command": command}})
        result = subprocess.run(["/bin/bash", str(HOOK)], input=payload, text=True,
                                capture_output=True, env=self.env, cwd=self.root)
        self.assertEqual(result.returncode, expected, result.stderr)
        if expected == 2:
            self.assertTrue(result.stderr.startswith("Blocked by .claude/hooks/git-guardrails.sh:"))
        return result.stderr

    def test_branch(self):
        for flags in ["-D", "-df", "-fd", "-d -f", "-f -d", "--delete -f",
                      "-d --force", "--force --delete", "--delete --force", "'-df'"]:
            self.check(2, "git branch " + flags + " topic")
        for flags in ["-d", "-f", "--delete", "-d -- -f", "-- -D", "-d --format=%f",
                      "-d --no-force", "-d -f --no-force", "-f --no-delete"]:
            self.check(0, "git branch " + flags + " topic")


if __name__ == "__main__":
    unittest.main()
