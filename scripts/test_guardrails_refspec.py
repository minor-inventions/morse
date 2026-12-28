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

    def test_push(self):
        for args in ["origin :topic", "upstream ':refs/heads/old'", "origin HEAD :old",
                     "origin :\"old\"", "origin -- :old", ":old"]:
            self.check(2, "git push " + args)
        for args in ["origin :", "origin HEAD:topic", "origin topic", "origin --push-option=:ok HEAD",
                     "origin --push-option :ok HEAD", "origin HEAD:refs/heads/topic"]:
            self.check(0, "git push " + args)


if __name__ == "__main__":
    unittest.main()
