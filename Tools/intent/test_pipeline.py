"""Local tests without a model, network or raw data."""

import hashlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from mac_tasks import candidates
from mix import dump
from public_data import chat, clean, download, key, shards
from review import contributions, items, merge, prepare


class ImportTests(unittest.TestCase):
    def test_verified_cache(self):
        self.assertEqual(
            [len(shards(prefix)) for prefix in ("train-", "web", "minds")], [5, 8, 3]
        )
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "source"
            target = Path(folder) / "verified"
            source.write_bytes(b"sample")
            with self.assertRaises(ValueError):
                download(target, source.as_uri(), "wrong")
            self.assertFalse(target.exists())
            digest = hashlib.sha256(b"sample").hexdigest()
            download(target, source.as_uri(), digest)
            self.assertEqual(target.read_bytes(), b"sample")
            target.write_bytes(b"changed")
            with self.assertRaises(ValueError):
                download(target, source.as_uri(), digest)

    def test_filter(self):
        for value in [
            None,
            "email me at example@example.org",
            "my password is secret",
            "https://example.org now",
            "text 123-456-7890",
            "use [REDACTED] now",
            "word " * 40,
        ]:
            self.assertIsNone(clean(value))
        self.assertEqual(clean("  Explain   the tide  "), "Explain the tide")

    def test_exclude_ambiguous_sources(self):
        self.assertIsNone(chat("What is on my screen?", False))
        self.assertIsNone(chat("Draw this in another app", False))
        self.assertIsNone(chat("Tell me a joke", True))
        self.assertEqual(chat("Make that shorter", True), "followUp")
        self.assertEqual(chat("Draw a river delta", False), "createPicture")
        self.assertEqual(chat("Explain a river delta", False), "answer")

    def test_mac_source(self):
        record = {
            "system": "Darwin",
            "verify_feedback": {"quality": "ok"},
            "task_description_alignment": "High Alignment",
            "task_description_ambiguity": "None",
            "instruction": "Select row 32 in the spreadsheet",
        }
        self.assertEqual(
            list(
                candidates(
                    [
                        record,
                        dict(record, instruction="Select row 33 in the spreadsheet"),
                        dict(
                            record,
                            system="Windows",
                            instruction="Switch to another app",
                        ),
                    ],
                    set(),
                )
            ),
            [record["instruction"]],
        )

    def test_contributor_permission_veto(self):
        submission = {
            "purpose": "morse-evaluation-v1",
            "answers": [[0, "Review my browser", "observe"]],
        }
        records, permissions = contributions([submission])
        uid = next(iter(records))
        self.assertEqual(records[uid][1], "drawing")
        reports = [{"seat": seat, "votes": {uid: ["act", "input"]}} for seat in "AB"]
        self.assertEqual(
            merge(records, reports, permissions)[1][uid], "permission conflict"
        )
        with self.assertRaises(ValueError):
            contributions([{"answers": []}])

    def test_reviews(self):
        records = items([["Open the file", "fresh", "act", "agentnet"]])
        uid = next(iter(records))

        def vote(seat, label="act", permission="input"):
            return {"seat": seat, "votes": {uid: [label, permission]}}

        self.assertEqual(merge(records, [vote("A")])[1][uid], "incomplete")
        self.assertEqual(
            merge(records, [vote("A"), vote("B", "answer", "none")])[1][uid], "disagree"
        )
        self.assertEqual(
            merge(records, [vote(i, "answer") for i in "AB"])[1][uid],
            "permission conflict",
        )
        self.assertEqual(
            merge(records, [vote(i) for i in "AB"])[0],
            [["Open the file", "fresh", "act", "reviewed"]],
        )
        with self.assertRaises(ValueError):
            merge(records, [vote("A"), vote("A")])
        with tempfile.TemporaryDirectory() as folder:
            prepare(
                items([["</script><img src=x>", "fresh", "secretLabel"]]), Path(folder)
            )
            for path in Path(folder).glob("*.html"):
                body = path.read_text()
                self.assertNotIn("secretLabel", body)
                self.assertNotIn("<img src=x>", body)
                self.assertNotIn("REVIEW_ROWS", body)

    def test_group(self):
        self.assertEqual(
            key("Could you please draw 4 turtles?"), key("Draw 6 turtles.")
        )

    def test_frozen_splits(self):
        with patch("pathlib.Path.write_bytes") as write:
            for name in ("holdout", "mixed", "validation"):
                with self.assertRaises(RuntimeError):
                    dump(name, [])
            write.assert_not_called()


if __name__ == "__main__":
    unittest.main()
