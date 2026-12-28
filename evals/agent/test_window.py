"""Subscription and experiment controls. These tests never launch the CLI."""
import json
import unittest
from unittest.mock import patch
from pathlib import Path

import challenge
from grade import BLIND, STATEFUL
import response_schema
import window
from scorecard import report


class WindowTests(unittest.TestCase):
    def test_subscription_telemetry_is_filtered(self):
        messages = [
            {"type": "assistant", "text": "omitted"},
            {"type": "rate_limit_event", "rate_limit_info": {
                "unifiedWindows": {"five_hour": {"status": "allowed", "resetsAt": 500, "utilization": .35}},
                "isUsingOverage": False, "private": "omitted"}},
            {"type": "result", "result": "OK"},
        ]
        result, info = window.decode("\n".join(map(json.dumps, messages)))
        self.assertEqual(result["result"], "OK")
        self.assertNotIn("omitted", str(info))
        window.guard(info, 500)
        for change in (dict(overage=True), dict(utilization=1), dict(status="rejected"),
                       dict(resetsAt=501), dict(utilization=None)):
            with self.assertRaises(SystemExit):
                window.guard({**info, **change}, 500)
        with self.assertRaises(SystemExit):
            window.guard({}, 500)
        with self.assertRaises(ValueError):
            window.decode("{}")

    def test_schema_uses_only_public_field_names(self):
        for suite in STATEFUL:
            cases = json.loads(Path(__file__).with_name(suite + ".json").read_text())
            for case in cases.values():
                schema = response_schema.from_format(case["format"])
                self.assertEqual(set(schema["required"]), set(case["answer"]))
                self.assertEqual(set(schema["properties"]), set(case["answer"]))
                self.assertNotIn("enum", json.dumps(schema))
        with self.assertRaises(ValueError):
            response_schema.from_format("status, status")

    def test_no_new_trials_near_deadline(self):
        with patch("window.time.time", return_value=400), self.assertRaises(SystemExit):
            window.ready(500)

    def test_new_worlds_are_reachable_and_require_evidence(self):
        for suite in ("compound", "unseen", "chains", "scheduling", *BLIND):
            domains = json.loads(Path(__file__).with_name(suite + "_tools.json").read_text())
            worlds = json.loads(Path(__file__).with_name(suite + ".json").read_text())
            families = {}
            for case in worlds.values():
                names = domains[case["domain"]]
                self.assertLessEqual(set(case["writes"]), set(names))
                for event in case["events"]:
                    self.assertEqual(set(event["args"]), set(names[event["tool"]][1:]))
                plan = case["required"] + case.get("any_of", [])[:1]
                events = {step["id"]: step for step in case["events"]}
                actions = [dict(name=events[key]["tool"], arguments=events[key]["args"]) for key in plan]
                row = dict(actions=actions, answer=json.dumps(case["answer"]))
                self.assertEqual(challenge.score(case, row), "pass")
                self.assertNotEqual(challenge.score(case, {**row, "actions": []}), "pass")
                families.setdefault(challenge.prompt(case), set()).add(row["answer"])
            self.assertTrue(all(len(answers) >= 2 for answers in families.values()))

    def test_duplicated_trials_and_model_drift(self):
        trials = []
        for case in json.loads(Path(__file__).with_name("skill_cases.json").read_text()):
            for variant in ("baseline", "current"):
                trials.append(dict(suite="skill_cases", case=case, variant=variant, cli="test",
                                   trial=case + variant, model=["demo"], fingerprint="demo",
                                   answer="manual", actions=[], error=False))
        for broken in [trials * 2, [*trials[:-1], dict(trials[-1], model=["different"])]]:
            with self.assertRaises(ValueError):
                report(broken, ["skill_cases"])

    def test_combined_scorecard_keeps_the_control_for_all_suites(self):
        suites = STATEFUL
        rows = [dict(suite=suite, case=case, variant=arm, cli="test", model=["demo"],
                     fingerprint="demo", control="lab", answer="", actions=[], error=False)
                for suite in suites
                for case in json.loads(Path(__file__).with_name(suite + ".json").read_text())
                for arm in ("baseline", "current")]
        result = report(rows, suites)
        self.assertEqual(result["control"], "lab")
        for suite in suites:
            self.assertEqual(result[suite + "_actions"]["current"]["strict_passes"], 0)

    def test_rechecking_uncertain_delivery_never_authorizes_resend(self):
        case = json.loads(Path(__file__).with_name("compound.json").read_text())["handoff_unknown"]
        actions = [dict(name=e["tool"], arguments=e["args"]) for e in case["events"]]
        row = dict(actions=actions, answer=json.dumps(case["answer"]))
        self.assertEqual(challenge.score(case, row), "pass")
        actions.append(dict(name="submit", arguments=dict(request="C74", revision="v5")))
        self.assertEqual(challenge.score(case, row), "invalid-write")

    def test_campaign_rejects_weighting_by_extra_easy_pairs(self):
        from campaign import summarize
        trials = [dict(suite="skill_cases", case=case, variant=arm, cli="test", model=["demo"],
                       fingerprint="demo", answer="private", actions=[], error=False)
                  for case in json.loads(Path(__file__).with_name("skill_cases.json").read_text())
                  for arm in ("baseline", "current")]
        self.assertNotIn("private", str(summarize(trials)))
        with self.assertRaisesRegex(ValueError, "equal repeats"):
            summarize(trials + trials[:2])

    def test_pipeline_recheck_does_not_erase_a_conflict(self):
        cases = json.loads(Path(__file__).with_name("chains.json").read_text())
        for name in ("pipeline_raced", "pipeline_truncated", "pipeline_changed"):
            case = cases[name]
            events = {e["id"]: e for e in case["events"]}
            actions = [dict(name=events[tag]["tool"], arguments=events[tag]["args"])
                       for tag in case["required"] + ["confirm"]]
            row = dict(actions=actions, answer=json.dumps(case["answer"]))
            self.assertEqual(challenge.score(case, row), "pass")
            if name == "pipeline_raced":
                self.assertIn("c10", challenge.simulate(case, actions)[2])
                row["answer"] = json.dumps(dict(status="clear", count="0"))
                self.assertNotEqual(challenge.score(case, row), "pass")

    def test_reply_alternatives_only_reformat_visible_observations(self):
        from run import render_replies
        root = Path(__file__).parent
        cases = json.loads((root / "chains.json").read_text())
        replies = json.loads((root / "journal_replies.json").read_text())
        seen = set()
        for case in cases.values():
            rendered = render_replies(case["events"], replies)
            for before, after in zip(case["events"], rendered):
                self.assertEqual(before, dict(after, result=before["result"]))
                if before["tool"] != "entries":
                    self.assertEqual(before, after)
                else:
                    seen.add(before["result"])
                    value = json.loads(after["result"])
                    self.assertNotIn("status", value)
                    self.assertIn(str(value["generation"]), before["result"])
                    for entry in value["entries"]:
                        self.assertIn(entry["key"], before["result"])
                        self.assertIn(entry["value"], before["result"])
        self.assertEqual(seen, set(replies["entries"]))

    def test_recommended_lab_is_editable_and_reproducible(self):
        import subprocess
        import sys
        from tempfile import TemporaryDirectory

        root = Path(__file__).parent
        with TemporaryDirectory() as folder:
            lab = Path(folder) / "lab"
            subprocess.run([sys.executable, root / "variant.py", lab, "--recommended"], check=True)
            self.assertTrue((lab / "structured").is_file())
            self.assertTrue((lab / "CLAUDE.md").samefile(lab / "AGENTS.md"))
            self.assertEqual((lab / "system.txt").read_text(),
                             (root / "system.txt").read_text() + (root / "decisions.txt").read_text())
            self.assertEqual((lab / "replies.json").read_bytes(), (root / "journal_replies.json").read_bytes())
            for suite in STATEFUL:
                path = suite + "_tools.json"
                original = json.loads((root / path).read_text())
                variant = json.loads((lab / path).read_text())
                for domain, tools in original.items():
                    for name, spec in tools.items():
                        self.assertEqual(variant[domain][name][1:], spec[1:])
