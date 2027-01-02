"""Exercise the shortcut worker with synthetic input and no compositor."""
import select
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "desktop"))
import meeting_keys as keys


def binding(key, mask=5, code=0):
    return f"bindd\n\tmodmask: {mask}\n\tsubmap: \n\tkey: {key}\n\tkeycode: {code}\n\tdispatcher: __lua\n\n"


class Shortcuts(unittest.TestCase):
    def test_conflicts_and_overrides(self):
        self.assertEqual(keys.letters({}), ("B", "N"))
        self.assertEqual(keys.letters({"MORSE_HIGHLIGHT_KEY": "k"}), ("K", "N"))
        self.assertEqual(keys.letters({"MORSE_QUICK_NOTE_KEY": "b"}), ("B", ""))
        for value in ("", "off", "Ö", "x;quit()"):
            self.assertEqual(keys.letters({"MORSE_HIGHLIGHT_KEY": value}), ("", "N"))
        binds = binding("CTRL + SHIFT + b") + binding("N", 9)
        self.assertEqual(keys.counts(binds, ("B", "N")), (1, 0))
        self.assertEqual(keys.counts(binds + binding("B"), ("B", "N")), (2, 0))
        self.assertEqual(keys.counts(binding("", code=56), ("B", "N")), (1, 1))
        self.assertIsNone(keys.counts("unavailable", ("B", "N")))

    def test_reload_rechecks_conflicts(self):
        with tempfile.TemporaryDirectory() as tmp, open(Path(tmp) / "events", "xb+", buffering=0) as stream:
            def fake(command, *args):
                if command == "binds":
                    return binding("A") if not stream.tell() else binding("B")
                with open(stream.name, "ab") as output:
                    if 'add("B", 0,' in args[0]:
                        output.write(b"3b")
                    else:
                        output.write(b"2n")

            with patch.object(keys, "hyprctl", fake), patch.object(keys.time, "monotonic", side_effect=[0, 0, 4, 4, 4]), \
                    patch.object(keys.select, "select", side_effect=[([], [], []), ([1], [], [])]), \
                    patch("builtins.print") as output:
                keys.listen(stream, ("B", "N"))
            self.assertEqual([c.args[0] for c in output.call_args_list], ["bound 3", "highlight", "bound 2", "quick"])

    def test_worker_pipe_close_releases_shortcuts(self):
        self.worker(False)

    def test_worker_termination_releases_shortcuts(self):
        self.worker(True)

    def worker(self, terminate):
        with tempfile.TemporaryDirectory() as tmp:
            fake = Path(tmp) / "hyprctl"
            fake.write_text(f"""#!{sys.executable}
from pathlib import Path
import sys
if sys.argv[1] == "binds":
    print({binding("A")!r})
elif "hl.bind(" in sys.argv[2]:
    Path(sys.argv[2].split('"')[1]).write_bytes(b"3bb.bn")
else:
    Path(__file__).with_name("stopped").touch()
""")
            fake.chmod(0o700)
            with subprocess.Popen([sys.executable, "-IB", keys.__file__], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, bufsize=0, env={"PATH": tmp, "HYPRLAND_INSTANCE_SIGNATURE": "fake"}) as child:
                self.assertTrue(select.select([child.stdout], [], [], 3)[0])
                self.assertEqual(child.stdout.readline(), b"bound 3\n")
                if terminate:
                    child.terminate()
                rest, _ = child.communicate(timeout=3)
                if not terminate:
                    self.assertEqual(rest, b"highlight\nhighlight\nhighlight\nquick\n")
                self.assertEqual(child.returncode, 0)
            self.assertTrue((Path(tmp) / "stopped").exists())

    @unittest.skipUnless(shutil.which("lua"), "needs Lua for the synthetic compositor")
    def test_native_callbacks_are_temporary_and_keep_every_tap(self):
        stub = """
        local binds = {}
        local timer
        local function enabled(self, on) self.enabled = on end
        hl = {
          bind = function(chord, callback, opts)
            assert(not (opts and opts.repeating))
            assert(not binds[chord])
            local binding = { set_enabled = enabled, enabled = true, press = callback }
            binds[chord] = binding
            return binding
          end,
          timer = function(callback, options)
            timer = { tick = callback, set_enabled = enabled, enabled = true }
            return timer
          end
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            stream = Path(tmp) / "events"
            stream.touch()
            start = keys.install(str(stream), ("B", "N"), (0, 0))
            again = keys.install(str(stream), ("B", "N"), (2, 1))
            stop = keys.stop(str(stream))
            next_session = Path(tmp) / "next"
            next_session.touch()
            restart = keys.install(str(next_session), ("B", "N"), (1, 1))
            omitted = keys.install(str(next_session), ("B", "N"), (0, 0))
            script = stub + f"""
            do {start} end
            local b, n = binds["CTRL + SHIFT + B"], binds["CTRL + SHIFT + N"]
            assert(b.enabled and n.enabled)
            b.press() b.press() b.press() n.press()
            do {stop} end
            assert(not b.enabled and not n.enabled)
            do {again} end
            assert(not b.enabled and n.enabled)
            n.press()
            local function restart() {restart} end
            restart()
            assert(not b.enabled and n.enabled)
            _G.morse_meeting_keys.owner = "/proc/missing-morse-worker/stat"

            restart()
            assert(b.enabled and n.enabled)
            do {omitted} end
            assert(b.enabled and n.enabled)
            b.press()
            io.write(io.open("{next_session}","r"):read("*a"))
            os.remove("{next_session}")
            io.write(io.open("{stream}","r"):read("*a"))
            os.remove("{stream}")
            timer.tick()
            assert(not b.enabled and not n.enabled)
            """
            result = subprocess.run(["lua", "-"], input=script, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "33b3bbbn2n")


if __name__ == "__main__":
    unittest.main()
