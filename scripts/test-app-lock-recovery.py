"""Exercise real process contention with a private cache and mock commands."""
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time
import unittest


class AppLock(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.lock = self.home / "Library/Caches/fyi.savi.morse/app.lock"
        self.env = dict(os.environ, HOME=temp.name, PATH=temp.name + ":" + os.environ["PATH"])
        for name, code in {
            "git": "echo /mock/worktree",
            "caffeinate": "touch \"$HOME/awake\"",
            "drive": 'mkdir "$HOME/active" || exit 42\n'
                     'touch "$HOME/started"\n'
                     'while [[ ! -f "$HOME/done" ]]; do sleep .05; done\n'
                     'rmdir "$HOME/active"',
        }.items():
            path = self.home / name
            path.write_text("#!/bin/bash\n" + code + "\n")
            path.chmod(0o700)
        self.script = Path(__file__).resolve().with_name("app-lock.sh")

    def start(self, *args):
        proc = subprocess.Popen([self.script, *args], env=self.env, start_new_session=True)
        self.addCleanup(self.stop, proc)
        return proc

    def stop(self, proc):
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()

    def wait_for(self, name):
        for _ in range(100):
            if (self.home / name).exists():
                return
            time.sleep(.05)
        self.fail(name)

    def test_crash_and_waiters(self):
        owner = self.start("drive")
        self.wait_for("started")
        self.wait_for("awake")
        self.assertEqual(int((self.lock / "pid").read_text()), owner.pid)
        self.assertEqual(self.start("false", "--no-wait").wait(5), 75)
        self.stop(owner)
        # Force recovery to rely on the kernel even if the PID looks live.
        (self.lock / "pid").write_text(str(os.getpid()))
        (self.home / "active").rmdir()
        (self.home / "done").touch()
        contenders = [self.start("drive") for _ in range(4)]
        for proc in contenders:
            self.assertEqual(proc.wait(12), 0)
        self.assertFalse(self.lock.exists())

    def test_interrupted_publication(self):
        # An interrupted new writer leaves only its private staging area.
        owner = self.lock.with_name("app.owner")
        owner.mkdir(parents=True)
        (owner / "pid").touch()
        proc = self.start("drive")
        self.wait_for("started")
        os.killpg(proc.pid, signal.SIGTERM)
        self.assertEqual(proc.wait(5), 130)
        self.assertFalse(self.lock.exists())
        self.assertEqual(self.start("--no-wait", "false").wait(5), 1)

    def test_legacy_publication(self):
        self.lock.mkdir(parents=True)
        pid = self.lock / "pid"
        for value in ("", str(os.getpid())):
            pid.write_text(value)
            self.assertEqual(self.start("--no-wait", "false").wait(5), 75)
            self.assertEqual(pid.read_text(), value)
        pid.write_text("2147483647")
        self.assertEqual(self.start("--no-wait", "false").wait(5), 1)


if __name__ == "__main__":
    unittest.main()
