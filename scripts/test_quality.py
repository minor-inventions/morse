import json
import tempfile
from types import SimpleNamespace
import uuid
from pathlib import Path
import unittest
from unittest.mock import patch

import quality
import do_coverage


class QualityTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.file = Path(directory.name) / "results.xml"

    def test_missing_skipped_and_failed_coverage(self):
        self.assertEqual(quality.coverage(self.file)["status"], "failed")
        with patch.object(quality, "SUITES", {"dictation": ["Take"], "assistant": ["Run"]}):
            for outcome in ("<skipped/>", "<failure/>", "<error/>", ""):
                self.file.write_text('<testsuite><testcase classname="Kit.Take"/>'
                                     f'<testcase classname="Kit.Run">{outcome}</testcase></testsuite>')
                result = quality.coverage(self.file)
                self.assertEqual(result["status"], "failed" if outcome else "passed")
                self.assertEqual(result["areas"]["dictation"], 1)

    def test_do_coverage_requires_each_named_check(self):
        groups = {area: [f"{area}Tests.case{i}" for i in range(4)] for area in do_coverage.AREAS}
        self.assertEqual(len(do_coverage.cases(groups)), 24)
        groups["routing"][1] = groups["direct"][0]
        with self.assertRaises(ValueError):
            do_coverage.cases(groups)
        for outcome in ("<skipped/>", "<failure/>", "<error/>"):
            self.file.write_text('<testsuite><testcase classname="Kit.TakeTests" name="ok()"/>'
                                 '<testcase classname="Kit.TakeTests" name="mixed(a:)"/>'
                                 f'<testcase classname="Kit.TakeTests" name="mixed(b:)">{outcome}</testcase>'
                                 '</testsuite>')
            self.assertEqual(do_coverage.passed(self.file), {"TakeTests.ok"})

    def test_visual_content_and_completion(self):
        lines = ["provider"] + [f"{name} expects flow\n{name} rendered 1 seconds" for name in quality.VISUALS]
        self.file.write_text("\n".join(lines))
        with self.assertRaises(ValueError):
            quality.visual_results(self.file)
        lines.append("done")
        self.file.write_text("\n".join(lines))
        self.assertEqual(quality.visual_results(self.file)["passed"], 19)
        self.file.write_text("\n".join(lines).replace("edit rendered 1 seconds", "edit wrong flow or content"))
        self.assertEqual(quality.visual_results(self.file)["failed"], ["edit"])

    def test_inconclusive_and_failure_precedence(self):
        checks = {"swift": {"status": "passed"}, "field": {"status": "insufficient"}}
        self.assertEqual(quality.status(checks), ("insufficient", 3))
        checks["swift"]["status"] = "failed"
        self.assertEqual(quality.status(checks), ("failed", 1))
        checks["swift"]["status"] = "passed"
        checks["field"]["status"] = "regression"
        self.assertEqual(quality.status(checks), ("failed", 1))

    def test_combined_report_detects_model_regression(self):
        def sample(start, model, duration):
            return [dict(id=str(uuid.UUID(int=start+i)), route="draw", chat=True, feature="visual",
                         model=model, provider="other", started=i, events=[], durationMS=duration,
                         outcome="committed") for i in range(10)]

        original = sample(1, "old", 400)
        baseline = self.file.with_name("before.json")
        baseline.write_text(json.dumps(dict(schema=1, records=original)))
        args = SimpleNamespace(current=str(self.file), baseline=str(baseline), base_build=None,
                               build=None, dev=False)
        for rows, expected in [(original, "insufficient"), (sample(30, "new", 1000), "insufficient"),
                               (sample(30, "old", 400), "no_alert"), (sample(30, "old", 700), "regression")]:
            self.file.write_text(json.dumps(dict(schema=1, records=rows)))
            report = quality.field_report(args)
            self.assertEqual(report["status"], expected)
        self.assertEqual(report["groups"][0]["alerts"], ["p50MS"])

    def test_scoreboard_rejects_incomplete_and_mixed_results(self):
        root = self.file.parent
        with self.assertRaises(ValueError):
            quality.validate_scoreboard(root, "parakeet-ultra")
        path = root / "synthetic.json"
        path.write_text(json.dumps(dict(set="synthetic", model="Cohere Nano")))
        with self.assertRaisesRegex(ValueError, "model mismatch"):
            quality.validate_scoreboard(root, "parakeet-ultra")

    def test_budget_violation_is_not_a_pass(self):
        metrics = dict.fromkeys(quality.SPEECH_METRICS, 100)
        args = SimpleNamespace(scoreboard_dir=self.file.parent, model="parakeet-ultra")
        with patch.object(quality, "validate_scoreboard"), patch("quality.subprocess.run") as run:
            run.return_value.stdout = "MORSE_METRICS=" + json.dumps(dict(metrics=metrics, violations=["budget"]))
            run.return_value.returncode = 1
            self.assertEqual(quality.accuracy(args)["status"], "failed")


if __name__ == "__main__":
    unittest.main()
