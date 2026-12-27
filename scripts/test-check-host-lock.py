"""A queued stale-lock reclaimer must recheck the published owner."""
import fcntl
import os
from pathlib import Path
import subprocess
import tempfile
import time

runner = Path(__file__).with_name("check-host-run.sh").read_text()
# Stop before any launchd or worktree operations, even on a broken takeover.
runner = runner.split("# A runner that")[0] + "exit 42\n"
runner = runner.replace('export PATH=', '# export PATH=')
with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    base = home / "fixture"
    lock = base / "lock"
    lock.mkdir(parents=True)
    (base / "repo.git").mkdir()
    (lock / "pid").write_text(str(os.getpid()))
    (lock / "boot").write_text("old")
    for name, body in {
        "git": "exit 0",
        "hostname": "echo fixture",
        "mkdir": """python3 - "$1.guard" <<'CHECK' || exit 1
import fcntl, sys
with open(sys.argv[1]) as guard:
    try:
        fcntl.flock(guard, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        pass
    else:
        sys.exit("directory created without guard")
CHECK
exec /bin/mkdir "$@"
""",
        "xcodebuild": "echo test",
        "sysctl": "echo 'sec = 1234'",
        "python3": 'touch "$HOME/ready"; exec /usr/bin/python3 "$@"',
        "launchctl": "exit 1",
    }.items():
        stub = home / name
        stub.write_text("#!/bin/bash\n" + body + "\n")
        stub.chmod(0o755)
    args = ["/bin/bash", "-c", runner, "runner", "fixture", "id", "sha", "test", "waiter", ":"]
    env = {"HOME": tmp, "PATH": f"{tmp}:/usr/bin:/bin"}
    with (base / "lock.guard").open("a") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)
        with subprocess.Popen(args, env=env, stdin=subprocess.DEVNULL) as waiter:
            try:
                for _ in range(500):
                    if (home / "ready").exists() or waiter.poll() is not None:
                        break
                    time.sleep(0.01)
                assert (home / "ready").exists() and waiter.poll() is None
                (lock / "boot").write_text("1234")
                (lock / "who").write_text("new owner")
            finally:
                fcntl.flock(guard, fcntl.LOCK_UN)
            assert waiter.wait(timeout=5) == 130  # EOF while waiting
            assert (lock / "who").read_text() == "new owner"
    (lock / "boot").write_text("old")
    assert subprocess.run(args, env=env, timeout=5).returncode == 42
    assert not lock.exists()
