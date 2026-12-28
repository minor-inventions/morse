import unittest

from do_latency import compare


def report(*times):
    runs = [
        dict(task="sample", kind="press", ok=True, harmed=False, overran=False,
             phases={"end": t, "planner": "test", "turns": 1}, why=["private"])
        for t in times
    ]
    return dict(complete=True, tasks=1, runs=runs, mode="Background", input="typed", decider="off")


class LatencyTests(unittest.TestCase):
    def test_matches_only_shared_successes(self):
        a, b = report(1, 100, 5), report(2, 900, 3)
        b["runs"][0]["ok"] = False
        a["runs"][1]["harmed"] = True
        table, failed = compare([a, b])
        self.assertTrue(failed)
        self.assertIn("Base | 2/3 | 1 | 0 | 1 | 5 | -", table)
        self.assertIn("Candidate | 2/3 | 0 | 0 | 1 | 3 | -", table)
        self.assertNotIn("private", table)

    def test_stopping_matters(self):
        bad = report(50)
        bad["runs"][0]["overran"] = True
        table, failed = compare([report(1), bad])
        self.assertTrue(failed)
        self.assertIn("Candidate | 0/1 | 0 | 1 | 0 | -", table)

    def test_blocks_and_tail(self):
        a = report(*range(1, 11))
        b = report(*range(11, 21))
        table, failed = compare([a, a, b, b])
        self.assertFalse(failed)
        self.assertIn("20/20 | 0 | 0 | 20 | 10.5 | 19", table)

    def test_requires_matched_inputs(self):
        for field, value in [("mode", "Drive"), ("input", "voice"), ("decider", "on"),
                             ("runs", []), ("complete", False), ("tasks", 2)]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                compare([report(1), dict(report(1), **{field: value})])
        with self.assertRaises(ValueError):
            compare([report(1), report(2, 3)])

    def test_missing_usage_is_not_a_cache_miss(self):
        a, b = report(10), report(5)
        a["runs"][0]["phases"].update(prompt=0, cached=0)
        b["runs"][0]["phases"].update(prompt=1500, cached=0)
        lines = compare([a, b])[0].splitlines()
        self.assertTrue(lines[2].endswith("1 | - | - | -"))
        self.assertTrue(lines[3].endswith("1 | 1500 | 0 | -"))
        self.assertEqual({len(line.split("|")) for line in lines}, {16})

    def test_remote_to_local(self):
        b = report(2)
        b["runs"][0]["phases"].update(planner="Mac ", turns=0)
        self.assertFalse(compare([report(1), b])[1])
        b["runs"][0]["phases"].update(planner="different", turns=1)
        with self.assertRaises(ValueError):
            compare([report(1), b])


if __name__ == "__main__":
    unittest.main()
