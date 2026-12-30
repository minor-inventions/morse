import hashlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from derby import MANIFESTS, ROSTER, main, parse_trials, prepare


class DerbyTests(unittest.TestCase):
    def test_only_trials_survive(self):
        rows = [dict(id="one", status="ok", text="Draft\n\nNext."), dict(id="two", status="error")]
        output = "Loading model…\n" + "".join("trial " + json.dumps(row) + "\n" for row in rows)
        self.assertEqual(parse_trials(output, ["one", "two"]), rows)
        for ids in (["one"], ["two", "one"], ["one", "two", "three"]):
            with self.assertRaises(ValueError):
                parse_trials(output, ids)

    def test_detail_audio_is_pinned_separately(self):
        with tempfile.TemporaryDirectory() as folder, patch("derby.subprocess.run") as convert:
            root = Path(folder)
            clips = root / "clips/detail-v1"
            clips.mkdir(parents=True)
            manifest = json.dumps([dict(id="one", target="Send it.",
                                        sha256=hashlib.sha256(b"clip").hexdigest())]).encode()
            (root / "detail-v1.json").write_bytes(manifest)
            with patch.dict(MANIFESTS, {"detail-v1": hashlib.sha256(manifest).hexdigest()}):
                wav = clips / "one.wav"
                wav.write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    prepare(root, root, "detail-v1")
                convert.assert_not_called()
                wav.write_bytes(b"clip")
                path, ids = prepare(root, root, "detail-v1")
                self.assertEqual(ids, ["one"])
                self.assertEqual(json.loads(path.read_text())["name"], "derby-detail-v1")
                convert.assert_called_once()

    @patch("derby.platform.platform", return_value="test")
    def test_roster_is_optional_and_labeled(self, _platform):
        def run(cmd, **kwargs):
            if cmd[0] == "git":
                return ""
            names = Path(cmd[cmd.index("--words") + 1]).read_text().splitlines()
            self.assertEqual(names, [f"{name.lower()} -> {name}" for name in ROSTER])
            return 'trial {"id":"one","status":"error"}'

        with patch("sys.argv", ["derby.py", ".", "--protocol", "detail-v1", "--roster"]), \
             patch("derby.prepare", return_value=(Path("set.json"), ["one"])), \
             patch("derby.subprocess.check_output", side_effect=run), \
             patch("sys.stdout", new_callable=io.StringIO) as stream:
            main()
            report = json.loads(stream.getvalue())
            self.assertEqual(report["manifest"], MANIFESTS["detail-v1"])
            self.assertIn("synthetic roster", report["reports"][0]["app"]["name"])

    @patch("derby.platform.platform", return_value="test")
    def test_vocabulary_controls_are_labeled_and_independent(self, _platform):
        for flags, no_words, no_boost, label in [
            ([], False, False, "Morse parakeet-unified"),
            (["--no-vocabulary"], True, True, "Morse parakeet-unified + no vocabulary"),
            (["--roster", "--no-boost"], False, True,
             "Morse parakeet-unified + synthetic roster + text dictionary only"),
        ]:
            with self.subTest(flags=flags), \
                 patch("sys.argv", ["derby.py", ".", "--protocol", "detail-v1", *flags]), \
                 patch("derby.prepare", return_value=(Path("set.json"), ["one"])), \
                 patch("derby.subprocess.check_output", side_effect=[
                     "abc", "", 'trial {"id":"one","status":"error"}']) as run, \
                 patch("sys.stdout", new_callable=io.StringIO) as stream:
                main()
                cmd = run.call_args.args[0]
                self.assertEqual("--no-words" in cmd, no_words)
                self.assertEqual("--no-boost" in cmd, no_boost)
                self.assertEqual("--words" in cmd, "--roster" in flags)
                self.assertEqual(json.loads(stream.getvalue())["reports"][0]["app"]["name"], label)

    def test_conflicting_controls_stop_before_inference(self):
        for extra in ("--roster", "--no-boost"):
            with patch("sys.argv", ["derby.py", ".", "--protocol", "detail-v1", "--no-vocabulary", extra]), \
                 patch("sys.stderr", io.StringIO()), self.assertRaises(SystemExit) as error:
                main()
            self.assertEqual(error.exception.code, 2)

    def test_roster_cannot_change_v1(self):
        with patch("sys.argv", ["derby.py", ".", "--roster"]), patch("sys.stderr", io.StringIO()):
            with self.assertRaises(SystemExit) as error:
                main()
            self.assertEqual(error.exception.code, 2)

    def test_changed_corpus_rejected_before_conversion(self):
        with tempfile.TemporaryDirectory() as folder, patch("derby.subprocess.run") as convert:
            path = Path(folder)
            (path / "v1.json").write_text("[]")
            with self.assertRaises(ValueError):
                prepare(path, path)
            convert.assert_not_called()


if __name__ == "__main__":
    unittest.main()
