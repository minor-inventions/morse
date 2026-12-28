"""Synthetic histories for context_history. No real session data is needed."""
import json
from pathlib import Path
import tempfile
import unittest

from context_history import Call, marker, relation, summarize


def event(key, command=None, error=None, session="private", date=None):
    if command:
        block = dict(type="tool_use", id=key, name="Bash", input={"command": command})
    else:
        block = dict(type="tool_result", tool_use_id=key, is_error=bool(error), content=error or "ok")
    return json.dumps(dict(sessionId=session, timestamp=date, message={"content": [block]}))


class ContextTests(unittest.TestCase):
    def scan(self, lines):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "sample-morse"
            folder.mkdir()
            (folder / "a.jsonl").write_text("\n".join(lines[:2]))
            (folder / "b.jsonl").write_text("\n".join(lines))
            return summarize(Path(tmp))

    def test_retry_and_redaction(self):
        command = "cat private.txt; ls private.log 2>/dev/null"
        report = self.scan([event("1", command), event("1", error="Exit code 1"),
                            event("2", command), event("2")])
        self.assertEqual(report["events"], 1)
        self.assertEqual(report["strongest_relation_next_four"], {"identical_non_error": 1})
        self.assertEqual(report["command_features_overlapping"]["final_ls_with_stderr_discard"], 1)
        self.assertNotIn("private", json.dumps(report))

    def test_parallel_and_unrelated_calls_excluded(self):
        lines = [event("1", "grep foo file"), event("2", "grep foo file"),
                 event("1", error="Exit code 1"), event("2"),
                 event("3", "grep foo file", session="elsewhere"),
                 event("4", "grep foo file", date="2026-12-27T16:20Z")]
        self.assertEqual(self.scan(lines)["strongest_relation_next_four"], {"no_later_call": 1})

    def test_four_call_horizon(self):
        lines = [event("1", "grep foo file"), event("1", error="Exit code 1")]
        lines += [event(str(x), "echo unrelated") for x in range(2, 6)]
        lines.extend([event("6", "grep foo file"), event("6")])
        self.assertEqual(self.scan(lines)["strongest_relation_next_four"], {"unrelated": 1})

    def test_markers_and_relation(self):
        self.assertEqual(marker("Exit code 1\nTest run with 3 tests passed after 1s"), "test_pass_line")
        self.assertEqual(marker("Exit code 1\nFile.swift:9:1: error: typo"), "swift_diagnostic")
        self.assertEqual(relation(Call(1, "Bash", "cat p/test.log"),
                                  Call(2, "Bash", "ls q/test.log")), "shared_basename")
        self.assertEqual(relation(Call(1, "Bash", "echo " + "a"*60),
                                  Call(2, "Bash", "echo " + "a"*59 + "b")), "similar")


if __name__ == "__main__":
    unittest.main()
