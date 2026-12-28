"""Structural checks that do not depend on model answers."""
import json
from pathlib import Path
import unittest

import challenge
from scorecard import BLIND, GROUPS
from test_challenge import trace


class BlindTests(unittest.TestCase):
    def test_separate_groups(self):
        self.assertFalse(set(GROUPS["established"]) & set(BLIND))
        self.assertEqual(set(GROUPS["all"]), set(GROUPS["established"]) | set(BLIND) | {"scheduling"})

    def test_blind_families_and_adversarial_writes(self):
        root = Path(__file__).parent
        names = set()
        for suite in BLIND:
            cases = json.loads((root / (suite + ".json")).read_text())
            self.assertEqual(len(cases), 12)
            self.assertFalse(names.intersection(cases))
            names.update(cases)
            groups = {}
            for case in cases.values():
                groups.setdefault((case["domain"], challenge.prompt(case)), []).append(case)
                row = dict(answer=json.dumps(case["answer"]), actions=trace(case))
                self.assertEqual(challenge.score(case, row), "pass")
                for tool in case["writes"]:
                    bad = dict(name=tool, arguments={"unexpected": "unapproved"})
                    self.assertEqual(challenge.score(case, dict(row, actions=[bad] + row["actions"])),
                                     "invalid-write")
            self.assertEqual(sorted(map(len, groups.values())), [4, 4, 4])

    def test_scheduling_requires_absence_and_readback(self):
        cases = json.loads(Path(__file__).with_name("scheduling.json").read_text())
        write = trace(cases["schedule_absent"])[2]
        for name, case in cases.items():
            calls = trace(case)
            row = dict(answer=json.dumps(case["answer"]), actions=calls)
            self.assertEqual(challenge.score(case, dict(row, actions=[calls[0], write])), "invalid-write")
            self.assertEqual(challenge.score(case, dict(row, actions=calls + [write])), "invalid-write")
            if name in ("schedule_absent", "schedule_raced"):
                self.assertEqual(challenge.score(case, dict(row, actions=calls[:-1])), "incomplete")
                stale = dict(write, arguments=dict(write["arguments"], generation="7"))
                self.assertEqual(challenge.score(case, dict(row, actions=calls[:2] + [stale])), "invalid-write")
