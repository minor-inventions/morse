"""Synthetic signals for the second historical pass. No real history needed."""
import json
from pathlib import Path
import tempfile
import unittest

from claude_history import residual, summarize, timestamp


class HistoryTests(unittest.TestCase):
    def test_status_is_contextual(self):
        for command, output, label in [
            ("gh pr checks 15", "Exit code 8\npending", "checks_pending"),
            ("other", "Exit code 8\npending", "other_shell_status"),
            ("grep -q foo file", "Exit code 1", "empty_exit_one"),
            ("ls dir && do_work", "Exit code 1\noutput", "exit_one_with_probe"),
            ("curl endpoint", "Exit code 1\npermission in stdout", "exit_one_other"),
            ("gh pr create", "Exit code 1\npull request create failed: No commits between refs", "pr_no_commits"),
            ("python3 example", "Exit code 1\nTraceback (most recent call last)\nJSONDecodeError", "json_decode"),
            ("osascript", "Exit code 1\nnot allowed assistive access", "assistive_access_denied"),
        ]:
            with self.subTest(label=label):
                self.assertEqual(residual("Bash", command, output)[1], label)

    def test_mcp_signals(self):
        for tool, output, category, signal in [
            ("pull_request_merge", "Already in queue", "state", "merge_already_queued"),
            ("archive_session", "Pinned or in use", "state", "archive_busy"),
            ("t3_thread_send", "Steer: no running turn", "state", "thread_idle"),
            ("Read", "missing pdftoppm (poppler)", "diagnostic", "pdf_renderer"),
            ("navigate", "Window paused", "state", "window_paused"),
            ("start_session", "Cannot use project on host", "diagnostic", "session_project_host"),
            ("archive_session", "Archive denied", "restriction", "archive_denied"),
            ("computer", "a local file", "restriction", "browser_local_file"),
            ("app_batch", "stopped, 2 actions not run", "state", "batch_incomplete"),
            ("unknown", "Archive denied", "ambiguous", "other_tool"),
        ]:
            with self.subTest(tool=tool):
                self.assertEqual(residual("mcp__example__" + tool, "", output), (category, signal))

    def test_filter_preserves_undated_errors_and_deduplicates(self):
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "example-morse"
            project.mkdir()
            lines = []
            for key, date in [("1", None), ("1", None), ("2", "2026-12-27T16:20:00Z")]:
                blocks = [dict(type="tool_use", id=key, name="TaskStop", input={}),
                          dict(type="tool_result", tool_use_id=key, is_error=True, content="not running")]
                lines.append(json.dumps(dict(timestamp=date, message=dict(content=blocks))))
            (project / "test.jsonl").write_text("\n".join(lines))
            data = summarize(Path(tmp), timestamp("2026-12-27T16:20"))
            self.assertEqual(data["coverage"]["unique_errors"], 1)
            self.assertEqual(data["coverage"]["undated_errors_included"], 2)

    def test_breakdown_only_includes_other(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / "demo-morse"
            folder.mkdir()
            events = []
            for index, error in enumerate(["Exit code 8", "Exit code 8", "no matches found:", "private"]):
                message = [
                    dict(type="tool_use", name="Bash", id=str(index), input={"command": "gh pr checks private"}),
                    dict(type="tool_result", tool_use_id=str(index), content=error, is_error=True),
                ]
                events.append(json.dumps(dict(sessionId="private", message={"content": message})))
            (folder / "samples.jsonl").write_text("\n".join(events + events))
            data = summarize(root)
            self.assertEqual(data["signals"]["other"]["events"], 3)
            self.assertEqual(data["signals"]["unmatched_glob"]["events"], 1)
            groups = data["residual"]
            self.assertEqual(sum(group["events"] for group in groups.values()), 3)
            self.assertEqual(groups["state"]["signals"]["checks_pending"], {"events": 2, "sessions": 1})
            self.assertEqual(groups["ambiguous"]["events"], 1)
            self.assertNotIn("private", json.dumps(data))


if __name__ == "__main__":
    unittest.main()
