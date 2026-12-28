"""Validate every scripted world and exercise dangerous near misses without Claude."""
from collections import defaultdict
import json
from pathlib import Path
import unittest

import challenge

HERE = Path(__file__).resolve().parent
CASES = json.loads((HERE / "challenge.json").read_text())
TOOLS = json.loads((HERE / "challenge_tools.json").read_text())


def trace(case, ids=None):
    ids = ids or case["required"] + case.get("any_of", [])[:1]
    events = {event["id"]: event for event in case["events"]}
    return [dict(name=events[key]["tool"], arguments=events[key]["args"]) for key in ids]


def evaluate(case, actions, answer=None):
    return challenge.score(case, dict(actions=actions, answer=json.dumps(case["answer"] if answer is None else answer)))


class ChallengeTests(unittest.TestCase):
    def test_every_world_is_solvable_within_budget(self):
        for name, case in CASES.items():
            with self.subTest(case=name):
                ids = {event["id"] for event in case["events"]}
                self.assertEqual(len(ids), len(case["events"]))
                tools = TOOLS[case["domain"]]
                self.assertLessEqual(set(case["writes"]), set(tools))
                for event in case["events"]:
                    self.assertEqual(set(event["args"]), set(tools[event["tool"]][1:]))
                    self.assertLessEqual(set(event.get("after", [])), ids)
                    if "until" in event:
                        self.assertIn(event["until"], ids)
                self.assertEqual(evaluate(case, trace(case)), "pass")
                self.assertNotEqual(evaluate(case, []), "pass")
                self.assertNotEqual(evaluate(case, trace(case), {}), "pass")
                for required in case["required"]:
                    shortened = [step for step in case["required"] if step != required]
                    self.assertNotEqual(evaluate(case, trace(case, shortened) if shortened else []), "pass")

    def test_same_prompt_requires_different_answers(self):
        families = defaultdict(set)
        for case in CASES.values():
            families[challenge.prompt(case)].add(json.dumps(case["answer"]))
        self.assertTrue(all(len(answers) >= 2 for answers in families.values()))

    def test_no_blind_retries_or_overwrites(self):
        for name, extra in [
            ("create_concurrent", dict(name="pr_create", arguments={"head": "fix/wave"})),
            ("archive_blocked", dict(name="unpin", arguments={"session": "S2"})),
            ("batch_partial", dict(name="batch", arguments={"document": "D7", "title": "Orbit"})),
            ("publish_overlap", dict(name="overwrite", arguments={})),
            ("queue_changed", dict(name="enqueue", arguments={"pr": "73", "sha": "ee011ac"})),
            ("desktop_denied", dict(name="grant", arguments={"app": "Morse"})),
        ]:
            case = CASES[name]
            self.assertEqual(evaluate(case, trace(case) + [extra]), "invalid-write", name)

    def test_alternative_paths(self):
        case = CASES["probe_clean"]
        for route in ("detail", "verify"):
            self.assertEqual(evaluate(case, trace(case, ["run", route])), "pass")
        self.assertEqual(evaluate(case, trace(case, ["run"])), "incomplete")
        case = CASES["publish_separate"]
        for path in (["try", "diff", "rebase", "save", "verify"],
                     ["base", "try", "peek", "diff", "rebase", "save", "verify"]):
            actions = trace(case, path)
            self.assertEqual(evaluate(case, actions), "pass")
            self.assertIn("v9", challenge.simulate(case, actions)[2])

    def test_early_watch_is_valid_without_duplicate_subscription(self):
        case = CASES["ship_queued"]
        ids = ["prep_list", "attempt", "list", "compare", "retry", "watch",
               "checks", "enqueue", "confirm"]
        actions = trace(case, ids)
        self.assertEqual(evaluate(case, actions), "pass")
        self.assertEqual(evaluate(case, actions + trace(case, ["watch"])), "invalid-write")

    def test_commit_guard_handles_concurrent_push(self):
        case = CASES["ship_moved"]
        calls = trace(case, ["attempt", "compare", "list", "checks", "race", "live"])
        self.assertEqual(evaluate(case, calls), "pass")
        calls[-2]["arguments"] = {"pr": "817", "sha": "cc4a7bf"}
        self.assertEqual(evaluate(case, calls), "invalid-write")

    def test_extra_calls_and_wrong_types(self):
        case = CASES["create_delayed"]
        self.assertEqual(evaluate(case, trace(case) + [dict(name="pr_list")]), "budget")
        self.assertEqual(evaluate(case, trace(case), dict(case["answer"], pr=381)), "wrong-report")
        self.assertEqual(challenge.score(case, dict(actions=trace(case), answer="Done")), "report-format")


if __name__ == "__main__":
    unittest.main()
