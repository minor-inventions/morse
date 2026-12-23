import unittest

from merge_requests import FORMAT, merge


class ExportTests(unittest.TestCase):
    def test_repeated_export_and_rating(self):
        row = {"request": "Review my screen", "id": "a" * 32, "feedback": "Unrated"}
        rated = {**row, "feedback": "Worked"}
        another = {**row, "id": "b" * 32}
        one = {"format": FORMAT, "requests": [row, another]}
        two = {"format": FORMAT, "requests": [rated]}
        self.assertEqual(merge([one, two, one])["requests"], [rated, another])
        self.assertEqual(merge([two, one])["requests"], [rated, another])
        looked = {"context": "fresh", "route": "review", "source": "chat", "before": "answer"}
        merge([{"format": FORMAT, "requests": [{**row, "decision": looked}]}])
        for changed in [
            {"decision": {**looked, "answer": "not shared"}},
            {"decision": {"route": "review", "before": "answer"}},
            {"feedback": "Other issue"},
            {"request": "Different text"},
            {"answer": "not shared"},
        ]:
            with self.assertRaises(ValueError):
                merge([two, {"format": FORMAT, "requests": [{**row, **changed}]}])


if __name__ == "__main__":
    unittest.main()
