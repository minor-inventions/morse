"""Remixed cases keep the same obligations, with new requests and targets."""
import json
from pathlib import Path
import unittest

import challenge
from grade import grade
from remix import transform
import response_schema
from scorecard import report
from test_challenge import trace


class RemixTests(unittest.TestCase):
    def test_all_cases_replay_with_new_arguments_only(self):
        for suite in ("challenge", "compound"):
            prompts = {}
            cases = json.loads(Path(__file__).with_name(suite + ".json").read_text())
            for name, original in cases.items():
                case = transform(name, original)
                self.assertNotEqual(case["prompt"], original["prompt"])
                self.assertEqual(prompts.setdefault(original["prompt"], challenge.prompt(case)), challenge.prompt(case))
                self.assertEqual(set(response_schema.from_format(case["format"])["required"]), set(case["answer"]))
                self.assertEqual(case["required"], original["required"])
                self.assertEqual(case["budget"], original["budget"])
                row = dict(case=name, suite=suite, remix=True, error=False,
                           actions=trace(case), answer=json.dumps(case["answer"]))
                self.assertEqual(grade(row), "pass", name)
                if trace(case) != trace(original):
                    self.assertNotEqual(grade(dict(row, actions=trace(original))), "pass", name)

    def test_arms_cannot_use_different_wording(self):
        row = dict(case="index_hit", suite="compound", error=False, variant="baseline",
                   cli="test", model=["demo"], control="lab")
        with self.assertRaisesRegex(ValueError, "Mixed original"):
            report([row, dict(row, variant="current", remix=True)], ["compound"])
