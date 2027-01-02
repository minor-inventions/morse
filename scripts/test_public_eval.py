"""Check scoring rules. No new speech or meeting examples are part of the benchmark."""
import tempfile
import unittest
from pathlib import Path

from public_eval import contains_value


class ExactValues(unittest.TestCase):
    def test_preserves_case_and_symbols(self):
        self.assertTrue(contains_value("Pass --invite-only.", "--invite-only"))
        self.assertFalse(contains_value("invite only", "--invite-only"))
        self.assertFalse(contains_value("--INVITE-ONLY", "--invite-only"))

    def test_rejects_partial_identifiers_and_paths(self):
        self.assertFalse(contains_value("--invite-only-extra", "--invite-only"))
        self.assertFalse(contains_value("MY_API_KEY", "API_KEY"))
        self.assertFalse(contains_value("src/file.py.bak", "src/file.py"))
        self.assertFalse(contains_value("other/src/file.py", "src/file.py"))
        self.assertTrue(contains_value("Use `src/file.py`.", "src/file.py"))

    def test_only_scores_labeled_developer_values(self):
        from public_eval import developer_scores

        rows = [{"audio_id": "a", "entities": [
            {"type": "cli_flag", "canonical": "--invite-only"},
            {"type": "code_symbol", "canonical": "API_KEY"},
            {"type": "date", "canonical": "today"},
        ]}]
        scores = developer_scores(rows, {"a": "invite only API_KEY"})
        self.assertEqual(scores, {"cli_flag": (0, 1), "code_symbol": (1, 1)})
        with self.assertRaises(KeyError):
            developer_scores(rows, {})


class EvaluationKey(unittest.TestCase):
    def test_linux_decoder_ignores_personal_configuration(self):
        import os
        from unittest.mock import patch
        from public_eval import isolate_decoder

        with patch("sys.platform", "linux"), patch.dict(os.environ, XDG_CONFIG_HOME="/fixture", MORSE_CLEANUP="on"):
            isolate_decoder()
            self.assertEqual(os.environ["XDG_CONFIG_HOME"], "/nonexistent")
            self.assertEqual(os.environ["MORSE_CLEANUP"], "off")

    def test_linux_all_uses_the_pinned_nano_baseline(self):
        import hashlib
        import os
        from unittest.mock import patch
        from public_eval import evaluation_key

        with tempfile.TemporaryDirectory() as tmp:
            model = Path(tmp) / "weights"
            model.write_bytes(b"nano")
            pin = hashlib.sha256(model.read_bytes()).hexdigest()
            with (
                patch.dict(os.environ, MORSE_MODEL=str(model)),
                patch.object(Path, "read_text", return_value=f"sum={pin}"),
                patch("public_eval.subprocess.check_output", side_effect=["abc", b"", b""] * 3),
            ):
                self.assertEqual(evaluation_key(False, "all"), evaluation_key(False, "cohere-nano"))
                model.write_bytes(b"other")
                with self.assertRaisesRegex(ValueError, "pinned Cohere"):
                    evaluation_key(False, "all")


class MeetingTracks(unittest.TestCase):
    def test_separates_mic_from_call_and_rejects_unparsed_output(self):
        from public_eval import track_lines

        self.assertEqual(track_lines("[1:02.3-1:03.0] okay\n", "You"), [{"speaker": "You", "text": "okay"}])
        self.assertEqual(track_lines("", "Them"), [])
        with self.assertRaises(ValueError):
            track_lines("unexpected output", "Them")


class Repeatability(unittest.TestCase):
    def test_only_compare_matching_runs_and_keep_the_first_score(self):
        from public_eval import check_repeat

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertFalse(check_repeat(root, "first", "one"))
            self.assertFalse(check_repeat(root, "second", "two"))
            self.assertTrue(check_repeat(root, "first", "one"))
            with self.assertRaisesRegex(ValueError, "changed"):
                check_repeat(root, "first", "changed score")
            self.assertTrue(check_repeat(root, "first", "one"))

    def test_rejects_missing_or_duplicate_recordings(self):
        from public_eval import validate_clips

        with self.assertRaises(ValueError):
            validate_clips([], [])
        with self.assertRaises(ValueError):
            validate_clips([{"id": "x", "set": "values"}] * 300, [{"audio_id": "x"}] * 300)


class SearchFormats(unittest.TestCase):
    def test_same_meeting_id_and_turn_times_on_both_platforms(self):
        import json
        from meeting_search_eval import write_meeting, APART

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            mac = write_meeting(root, 31, ["one", "two"], mac=True)
            linux = write_meeting(root, 31, ["one", "two"], mac=False)
            self.assertEqual(mac.parent.name[:8], linux.stem[-8:])
            self.assertEqual(mac.name, "meeting.json")
            self.assertEqual(json.loads(mac.read_text())["transcript"][1]["start"], APART)
            self.assertIn("[0:05.0] two", json.loads(linux.read_text())["call"])


class ModelCoverage(unittest.TestCase):
    def test_all_models_use_separate_dictation_and_supported_meeting_runs(self):
        from unittest.mock import patch
        import public_eval as p

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sections = []
            with (
                patch.object(p, "dictation", return_value="") as dictate,
                patch.object(p, "prepare_meetings", return_value=([], {})) as prepare,
                patch.object(p, "meeting_scores", return_value="") as meetings,
            ):
                p.evaluate_speech("all", root, root, True, sections.append)
            self.assertEqual([c.args[-1] for c in dictate.call_args_list], list(p.speech_models(True)))
            for call in dictate.call_args_list:
                self.assertEqual(call.args[1][1:], ["--model", call.args[-1], "--write-down"])
            self.assertEqual([c.args[-1] for c in meetings.call_args_list], ["cohere-nano", "parakeet-ultra"])
            prepare.assert_called_once()
            self.assertIn("parakeet-multilingual", sections[-1])


    def test_platform_and_meeting_support(self):
        from public_eval import speech_models, meeting_model

        self.assertEqual(speech_models(False), ("cohere-nano",))
        self.assertEqual(speech_models(True), ("cohere-nano", "parakeet-ultra", "parakeet-multilingual", "tinyasr"))
        self.assertIsNone(meeting_model("tinyasr"))
        self.assertEqual(meeting_model("parakeet-multilingual"), "parakeet-ultra")


if __name__ == "__main__":
    unittest.main()
