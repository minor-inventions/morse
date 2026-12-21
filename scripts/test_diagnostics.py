import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import diagnostics as cli


class DiagnosticsTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.source = Path(directory.name) / "Example report.json"
        self.row = dict(id="abcde123-23ab-48fe-8234-123456789abc", route="edit",
                        outcome="failed", started=0, chat=True, events=[
                            dict(stage="privacy", code="blocked", ms=1),
                            dict(stage="delivery", code="rejected", ms=2)])
        self.source.write_text(json.dumps(dict(schema=1, records=[self.row])))

    def run_cli(self, *args):
        output = io.StringIO()
        with patch("sys.argv", ["diagnostics", *args, str(self.source), "--json"]), contextlib.redirect_stdout(output):
            cli.main()
        return json.loads(output.getvalue())

    def test_formats_filters_and_trace(self):
        self.assertEqual(self.run_cli("diagnose")["failures"][0]["signal"], "privacy.blocked")
        self.assertEqual(self.run_cli("trace", "ABCD")["started"], "2001-01-01T00:00:00+00:00")
        self.assertEqual(self.run_cli("failures", "--last", "1h")["total"], 0)
        with self.assertRaises(ValueError):
            self.run_cli("trace", "abcd00")
        with self.assertRaises(ValueError):
            self.run_cli("replay", "abcd")

    def test_mixed_results_and_ambiguous_prefix(self):
        good = dict(self.row, id="abcd4567-23ab-48fe-8234-123456789abc", outcome="committed",
                    started="2026-01-01T00:00:00Z")
        self.source = self.source.with_suffix(".zip")
        with zipfile.ZipFile(self.source, "w") as z:
            z.writestr("manifest.json", '{"schema":"1"}')
            z.writestr("traces.json", json.dumps(dict(schema=1, records=[good, self.row])))
        self.assertEqual(len(self.run_cli("failures")["failures"]), 1)
        with self.assertRaises(ValueError):
            self.run_cli("trace", "abcd")
        with zipfile.ZipFile(self.source, "a") as z:
            z.writestr("../unexpected", "")
        with self.assertRaises(ValueError):
            self.run_cli("diagnose")

    def test_capture_list_is_metadata_only(self):
        item = dict(id=self.row["id"], program="sensitive", attempt=0)
        self.source.write_text(json.dumps(dict(replaySchema=1, items=[item])))
        self.assertEqual(self.run_cli("replay"), [dict(id=self.row["id"], attempt=0)])
        with self.assertRaises(ValueError):
            self.run_cli("diagnose")

    def test_reason_and_schema(self):
        self.row["events"].insert(0, dict(stage="renderer", code="rejected", quality="motion", ms=0))
        self.row["events"].pop(1)
        self.assertEqual(cli.finding(self.row), ("renderer.motion", "SpatialQuality.swift"))
        for invalid in [dict(schema=2, records=[]), dict(schema=1, records=[dict(self.row, prompt="private")])]:
            with self.assertRaises(ValueError):
                cli.records(invalid)


if __name__ == "__main__":
    unittest.main()
