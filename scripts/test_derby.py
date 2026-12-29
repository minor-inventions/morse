import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from derby import parse_trials, prepare


class DerbyTests(unittest.TestCase):
    def test_only_trials_survive(self):
        rows = [dict(id="one", status="ok", text="Draft\n\nNext."), dict(id="two", status="error")]
        output = "Loading model…\n" + "".join("trial " + json.dumps(row) + "\n" for row in rows)
        self.assertEqual(parse_trials(output, ["one", "two"]), rows)
        for ids in (["one"], ["two", "one"], ["one", "two", "three"]):
            with self.assertRaises(ValueError):
                parse_trials(output, ids)

    def test_changed_corpus_rejected_before_conversion(self):
        with tempfile.TemporaryDirectory() as folder, patch("derby.subprocess.run") as convert:
            path = Path(folder)
            (path / "v1.json").write_text("[]")
            with self.assertRaises(ValueError):
                prepare(path, path)
            convert.assert_not_called()


if __name__ == "__main__":
    unittest.main()
