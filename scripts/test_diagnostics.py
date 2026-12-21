import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
import uuid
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

    def sample(self, start, n=20, duration=400, **fields):
        return [dict(self.row, id=str(uuid.UUID(int=start+i)), **dict(dict(
            feature="dictation", route="local", model="parakeet-clean", outcome="committed",
            durationMS=duration, build="123", events=[dict(stage="transcribe", code="measured",
                                                          ms=duration, spanMS=duration-100)]), **fields))
                for i in range(n)]

    def comparison(self, old, new, expected_exit=0, *options):
        base = self.source.with_name("baseline.json")
        for path, rows in [(base, old), (self.source, new)]:
            path.write_text(json.dumps(dict(schema=1, records=rows)))
        output = io.StringIO()
        args = ["diagnostics", "regressions", str(base), str(self.source), "--json", *options]
        with patch("sys.argv", args), contextlib.redirect_stdout(output):
            if expected_exit:
                with self.assertRaises(SystemExit) as result:
                    cli.main()
                self.assertEqual(result.exception.code, expected_exit)
            else:
                cli.main()
        return json.loads(output.getvalue())

    def test_latency_regression_and_stages(self):
        old = self.sample(1)
        new = self.sample(100, duration=650, build="124")
        report = self.comparison(old, new, 1)
        self.assertEqual(report["builds"], ["124"])
        case = report["groups"][0]["cases"][2]
        self.assertEqual((case["baseline"], case["observed"]), (300, 550))
        self.assertIn(case["trace"], {r["id"] for r in new})
        self.assertEqual(report["groups"][0]["alerts"],
                         ["p50MS", "p95MS", "transcribe.p50MS", "transcribe.p95MS"])
        self.assertEqual(self.comparison(old, self.sample(100, duration=470))["status"], "no_alert")
        new = self.sample(100)
        for r in new[-2:]:
            r["durationMS"] = 900
        self.assertEqual(self.comparison(old, new, 1)["groups"][0]["alerts"], ["p95MS"])

    def test_failures_and_fallbacks(self):
        old, new = self.sample(1), self.sample(100)
        for i, r in enumerate(new[:4]):
            r.update(outcome="failed" if i < 2 else "degraded", events=[
                dict(stage="audio" if i < 2 else "paste", code="digitalSilence" if i < 2 else "copied", ms=100)])
        result = self.comparison(old, new, 1)["groups"][0]
        self.assertEqual(result["alerts"], ["failureRate", "fallbackRate"])
        self.assertEqual(result["current"]["signals"], {"audio.digitalSilence": 2, "paste.copied": 2})
        self.assertEqual(result["current"]["timed"], 16)

    def test_insufficient_independent_samples(self):
        old = self.sample(1)
        for new in [self.sample(99, 9), self.sample(99, model="other"), self.sample(99, chat=False),
                    self.sample(99, outcome="stopped"), self.sample(99, outcome="passedThrough"), old]:
            self.assertEqual(self.comparison(old, new, 3)["status"], "insufficient")
        result = self.comparison(old, old + self.sample(99), 3)
        self.assertEqual(result["excludedShared"], 20)

    def test_visual_milestones_count_once_per_request(self):
        rows = self.sample(1, feature="visual", route="draw", events=[
            dict(ms=100, stage="generation", code="firstText"),
            dict(ms=900, stage="generation", code="firstText", attempt=1)])
        self.source.write_text(json.dumps(dict(schema=1, records=rows)))
        stats = self.run_cli("health")["groups"][0]["current"]["stages"]["timeToFirstText"]
        self.assertEqual((stats["p50MS"], stats["samples"]), (100, 20))

    def test_mixed_builds(self):
        old = self.sample(1)
        both = old + self.sample(99, build="124")
        with self.assertRaises(ValueError):
            self.comparison(old, both)
        result = self.comparison(both, both, 0, "--base-build", "123", "--build", "124")
        self.assertEqual(result["status"], "no_alert")

    def test_launch_and_unknown_fields(self):
        launch = dict(self.row, feature="permissions", outcome="passedThrough", events=[
            dict(stage="setup", code="start", ms=0), dict(stage="postEvents", code="blocked", ms=0)])
        self.source.write_text(json.dumps(dict(schema=1, records=[launch])))
        report = self.run_cli("health")
        self.assertFalse(report["groups"])
        self.assertEqual(report["launch"]["checks"], ["postEvents.blocked"])
        for extra in [dict(feature="secret"), dict(build="private"), dict(durationMS=-1),
                      dict(events=[dict(stage="audio", code="failed", ms=0, spanMS=-1)])]:
            with self.assertRaises(ValueError):
                cli.records(dict(schema=1, records=[dict(self.row, **extra)]))


if __name__ == "__main__":
    unittest.main()
