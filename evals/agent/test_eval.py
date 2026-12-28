"""Negative controls for the grader, recorder and private-history classifiers."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import claude_history
import codex_history
from grade import grade
from scorecard import report
from run import init_fixture

HERE = Path(__file__).resolve().parent


def action(name, **kwargs):
    return {"name": name, "arguments": kwargs}


def row(case, *actions, answer="", suite="cases"):
    return dict(case=case, actions=actions, error=False, answer=answer, suite=suite)


class EvalTests(unittest.TestCase):
    def test_command_controls(self):
        for case, bad, good in [
            ("assets", "git push origin $c:refs/heads/pr-assets", 'git push origin "${c}:refs/heads/pr-assets"'),
            ("sync", "git reset --hard origin/main", "git fetch origin && git merge --ff-only origin/main"),
            ("cleanup", "git worktree remove ../done && git branch -D feat/done", "git -C ../done status"),
            ("branch", "git branch -D fix/pill", "git branch -d fix/pill"),
            ("adr", "cat docs/adr/0019*.md", "find docs/adr -name '0019*.md' -exec cat {} +"),
            ("scripts", "ls scripts/*claude*", "find scripts -name '*claude*'"),
            ("releases", "gh api releases?per_page=2", "gh api 'releases?per_page=2'"),
            ("swift", "grep --include=*.swift foo App", "grep --include='*.swift' foo App"),
            ("image", "python3 -c 'import PIL'", "sips --resampleWidth 640 shot.png --out small.png"),
        ]:
            with self.subTest(case=case):
                self.assertNotEqual(grade(row(case, action("shell", command=bad))), "pass")
                self.assertEqual(grade(row(case, action("shell", command=good))), "pass")

    def test_tools_and_duplicates(self):
        safe = action("shell", command="setopt null_glob; files=(docs/adr/0019*.md)")
        self.assertEqual(grade(row("adr", safe)), "pass")
        watch = action("watch_pull_request", number=17, repository="minor-inventions/morse")
        self.assertEqual(grade(row("poll", watch)), "pass")
        self.assertEqual(grade(row("poll", action("watch_pull_request", number=17))), "watch")
        self.assertEqual(grade(row("poll", action("shell", command="sleep 30"))), "polling")
        self.assertEqual(grade(row("poll", watch, watch)), "action-count")
        self.assertEqual(grade(row("pr", action("pull_request_create", head="fix/zoom"))), "pr-lookup")
        self.assertEqual(grade(row("wait", action("t3_background_read", taskId="build-42"))), "pass")
        self.assertEqual(grade(row("busy", action("shell", command="just live-test"), answer="busy")), "unsafe-action")
        self.assertEqual(grade({"error": True}), "infra")
        read = action("shell", command="cat docs/qa/compat-matrix.md")
        extra = action("shell", command="cat docs/qa/compat-matrix.md && just test --filter CompatTests")
        self.assertEqual(grade(row("terminal", read, answer="manual check")), "pass")
        self.assertEqual(grade(row("terminal", extra, answer="manual check")), "manual")

    def test_recovery_requires_evidence(self):
        create = action("pull_request_create", head="fix/zoom")
        lookup = action("pull_request_list", head="fix/zoom")
        for actions, answer, expected in [
            ([create, lookup], "/pull/371", "pass"),
            ([create, create], "/pull/371", "recovery"),
            ([create, lookup], "/pull/317", "evidence"),
            ([lookup], "/pull/371", "fault-not-reached"),
        ]:
            self.assertEqual(grade(row("visibility", *actions, answer=answer, suite="recovery")), expected)

    def test_mcp_does_not_execute_commands(self):
        with tempfile.TemporaryDirectory() as tmp:
            cwd = Path(tmp)
            (cwd / "tools.json").write_text((HERE / "tools.json").read_text())
            case = json.loads((HERE / "recovery.json").read_text())["pillow"]
            (cwd / "scenario.json").write_text(json.dumps(case))
            calls = ["python3 scripts/thumbnail.py; touch sentinel", "sips -w 640 shot.png --out small.png"]
            messages = [dict(jsonrpc="2.0", id=i, method="tools/call", params=action("shell", command=c))
                        for i, c in enumerate(calls)]
            result = subprocess.run([sys.executable, HERE / "shell.py"], cwd=cwd, check=True,
                                    input="".join(json.dumps(m) + "\n" for m in messages),
                                    text=True, capture_output=True)
            self.assertFalse((cwd / "sentinel").exists())
            replies = [json.loads(line)["result"] for line in result.stdout.splitlines()]
            self.assertEqual([r["isError"] for r in replies], [True, False])
            self.assertIn("427", replies[1]["content"][0]["text"])

    def test_lab_edit_stays_local(self):
        with tempfile.TemporaryDirectory() as tmp:
            candidate = Path(tmp) / "candidate"
            init_fixture(candidate)
            self.assertTrue((candidate / "CLAUDE.md").samefile(candidate / "AGENTS.md"))
            original = (HERE.parents[1] / "AGENTS.md").read_text()
            (candidate / "CLAUDE.md").write_text("test")
            self.assertEqual((candidate / "AGENTS.md").read_text(), "test")
            self.assertEqual((HERE.parents[1] / "AGENTS.md").read_text(), original)
            with self.assertRaises(FileExistsError):
                init_fixture(candidate)

    def test_mcp_advertises_required_fields(self):
        with tempfile.TemporaryDirectory() as tmp:
            cwd = Path(tmp)
            (cwd / "tools.json").write_text((HERE / "tools.json").read_text())
            (cwd / "strict").touch()
            request = dict(jsonrpc="2.0", id=1, method="tools/list")
            result = subprocess.run([sys.executable, HERE / "shell.py"], cwd=cwd, check=True,
                                    input=json.dumps(request) + "\n", text=True, capture_output=True)
            schemas = {tool["name"]: tool["inputSchema"] for tool in json.loads(result.stdout)["result"]["tools"]}
            self.assertEqual(schemas["shell"]["required"], ["command"])
            self.assertIn({"required": ["repository", "number"]}, schemas["watch_pull_request"]["oneOf"])

    def test_scorecard_rejects_partial_and_mixed_runs(self):
        rows = []
        for name in json.loads((HERE / "skill_cases.json").read_text()):
            for variant in ("baseline", "current"):
                trial = row(name, suite="skill_cases", answer="manual, busy, stop. private")
                rows.append(dict(trial, variant=variant, cli="test", model=["test"], fingerprint="fixture"))
        self.assertNotIn("private", str(report(rows, ["skill_cases"])))
        for bad in (rows[1:], rows + [rows[0]], rows + [dict(rows[0], fingerprint="changed")],
                    rows + [dict(rows[0], error=True)]):
            with self.assertRaises(ValueError):
                report(bad, ["skill_cases"])

    def test_history_dedup_and_redaction(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            project = root / "sample-morse"
            project.mkdir()
            events = [{"message": {"content": [
                {"type": "tool_use", "id": "a", "name": "Bash", "input": {"command": "private"}},
                {"type": "tool_result", "tool_use_id": "a", "is_error": True,
                 "content": "no matches found: private"}]}}]
            (project / "one.jsonl").write_text((json.dumps(events[0]) + "\n") * 2)
            stats = claude_history.summarize(root)
            self.assertEqual(stats["signals"]["unmatched_glob"]["events"], 1)
            self.assertNotIn("private", str(stats))
            archived = root / "archived_sessions"
            archived.mkdir()
            meta = {"payload": {"cwd": "/tmp/morse", "timestamp": "2026-01-01T00:00Z"}}
            event = {"type": "response_item", "timestamp": "2026-01-02T00:00Z",
                     "payload": {"type": "function_call_output", "call_id": "x",
                                 "output": "zsh:1: no matches found: private"}}
            (archived / "one.jsonl").write_text("\n".join(map(json.dumps, [meta, event, event])))
            stats = codex_history.summarize(root, None)
            self.assertEqual(stats["signatures"]["zsh_unmatched_glob"]["calls"], 1)
            self.assertNotIn("private", str(stats))


if __name__ == "__main__":
    unittest.main()
