import unittest

from window_eval import changes, contains, coverage, modes, paired


class WindowScores(unittest.TestCase):
    def test_do_not_credit_unsupported_vocabulary(self):
        self.assertNotIn("aliases", modes("cohere-nano"))
        self.assertIn("aliases", modes("parakeet-ultra"))
        self.assertIn("combined", modes("tinyasr"))

    def test_production_and_experimental_coverage_are_independent(self):
        row = {"acoustic_word": "Qdrant", "context_word": "Quaint"}
        trial = {"production": ["react-query"], "terms": ["Qdrant", "Quaint"]}
        self.assertEqual(coverage([(row, trial)], "production"), (1, 1, 0, 0))
        self.assertEqual(coverage([(row, trial)], "terms"), (1, 0, 1, 1))

    def test_whole_tokens_and_apostrophes(self):
        self.assertTrue(contains("We're ready.", "we’re"))
        self.assertTrue(contains("Australia’s", "Australia"))
        self.assertTrue(contains("producers'", "producers"))
        self.assertFalse(contains("necessarily", "necessary"))
        self.assertFalse(contains("can’t", "can"))

    def test_count_recoveries_losses_and_new_leakage_separately(self):
        row = {"reference": "how to cache", "acoustic_word": "cache", "context_word": "cash"}
        self.assertEqual(changes(row, "how to cash", "how to cache"), (1, 0, 0))
        self.assertEqual(changes(row, "how to cache", "how to cash"), (0, 1, 1))
        self.assertEqual(changes(row, "cash", "cash"), (0, 0, 0))
        row["reference"] += " cash"
        self.assertEqual(changes(row, "cache", "cash"), (0, 1, 0))

    def test_missing_or_mismatched_baselines_fail(self):
        with self.assertRaises(ValueError):
            paired([{"baseline": "one"}], 1)
        with self.assertRaises(ValueError):
            paired([{"baseline": "one"}, {"baseline": "two"}], 1)


if __name__ == "__main__":
    unittest.main()
