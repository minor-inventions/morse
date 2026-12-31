import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import hunt


class HuntTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.trace = self.folder / "window-trace.txt"
        self.image = b"\x89PNG\r\n\x1a\nIEND\xaeB`\x82"

    def test_window_failures_and_missing_steps(self):
        self.assertTrue(hunt.inspect_run("windows", self.folder))
        (self.folder / "popover-shrunk.png").write_bytes(self.image)
        steps = list(hunt.WINDOWS) + [f"{section} same window {{frame}}" for section in hunt.SECTIONS]
        self.trace.write_text("\n".join(steps))
        self.assertEqual(hunt.inspect_run("windows", self.folder), [])
        for error in ["FAILED reopening for copy", "no status item", "no popover"]:
            self.trace.write_text("\n".join(steps + [error]))
            self.assertIn(error, hunt.inspect_run("windows", self.folder))
        for step in steps:
            self.trace.write_text("\n".join(line for line in steps if line != step))
            self.assertTrue(hunt.inspect_run("windows", self.folder), step)

    def dictation(self, folder):
        for name in hunt.FRAMES:
            for look in ("", "-dark"):
                (folder / f"pill-dictation-{name}{look}.png").write_bytes(self.image)

    def test_dictation_needs_actions_and_both_appearances(self):
        self.dictation(self.folder)
        log = self.folder / "run.log"
        self.assertTrue(hunt.inspect_run("dictation", self.folder))
        done = "snapshots: 50 images in /tmp/example\n"
        log.write_text(done)
        self.assertEqual(hunt.inspect_run("dictation", self.folder), [])
        for action in ("dictation controls, stops 0, cancels 1", "recovery controls, fixes 0, dismissals 1",
                       "hover exit"):
            log.write_text(f"snapshot failed for {action}\n" + done)
            self.assertIn("snapshot failed for " + action, hunt.inspect_run("dictation", self.folder))
        log.write_text("")
        self.assertTrue(hunt.inspect_run("dictation", self.folder))
        log.write_text(done)
        for name in ("exit", "exit-dark", "private", "private-dark"):
            path = self.folder / f"pill-dictation-{name}.png"
            for damage in (lambda: path.write_bytes(self.image[:-1]), path.unlink):
                damage()
                self.assertEqual(hunt.inspect_run("dictation", self.folder),
                                 ["missing or incomplete image: " + path.name])
            path.write_bytes(self.image)

    def test_command_uses_new_evidence_and_preserves_exit_status(self):
        # Exercise the CLI without launching a real app or changing desktop focus.
        def snapshot(command, **kwargs):
            if command[0] == "pgrep":
                return subprocess.CompletedProcess(command, 1)
            self.assertEqual(command[:2], ["just", "snapshots"])
            self.assertIn("MORSE_HUNT=1", command)
            out = Path(command[2])
            self.assertIn(f"MORSE_SNAPSHOT_{out.name.upper()}=1", command)
            if out.name == "windows":
                (out / "popover-shrunk.png").write_bytes(self.image)
                (out / "window-trace.txt").write_text(
                    "\n".join([*hunt.WINDOWS, *(f"{section} same window" for section in hunt.SECTIONS)]))
            else:
                self.dictation(out)
                kwargs["stdout"].write("snapshots: 14 images in test\n")
            return subprocess.CompletedProcess(command, exit_code)

        previous = Path.cwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.folder)
        folders = set()
        for exit_code in (0, 1):
            output = io.StringIO()
            with patch.object(sys, "argv", ["hunt", "--json"]), \
                    patch("hunt.subprocess.run", side_effect=snapshot), \
                    patch("hunt.subprocess.check_output", return_value="abc"), \
                    contextlib.redirect_stdout(output):
                self.assertEqual(hunt.main(), exit_code)
            report = json.loads(output.getvalue())
            # The default run checks both.
            self.assertEqual([result["suite"] for result in report["results"]], ["windows", "dictation"])
            folder = Path(report["results"][0]["folder"])
            self.assertEqual(json.loads((folder.parent / "report.json").read_text()), report)
            folders.add(folder)
        self.assertEqual(len(folders), 2)

    @patch("hunt.subprocess.run")
    def test_running_dev_blocks_launch(self, run):
        run.return_value.returncode = 0
        self.assertIn("blocked", hunt.run("windows", self.folder / "out")[0])
        run.assert_called_once()

    @patch("hunt.subprocess.run")
    def test_failed_launch_is_not_a_pass(self, run):
        run.side_effect = [subprocess.CompletedProcess([], 1), subprocess.CompletedProcess([], 75)]
        self.assertIn("75", hunt.run("windows", self.folder / "out")[0])


if __name__ == "__main__":
    unittest.main()
