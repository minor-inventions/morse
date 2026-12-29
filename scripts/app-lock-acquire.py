"""Try once. The shell keeps descriptor 9 open for the lifetime of the command."""
import fcntl
import os
from pathlib import Path
import shutil
import sys


def acquire(lock, pid):
    try:
        fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return False

    # Older checkouts use mkdir and kill -0. Publish a populated directory
    # via one exclusive symlink creation so they never see a partial PID.
    owner = lock.with_name("app.owner")
    if lock.is_symlink():
        if lock.readlink() != owner:
            raise RuntimeError("unexpected app lock link")
        # We hold the kernel lock, so this link survived a crash.
        lock.unlink()
    elif lock.exists():
        try:
            old_pid = (lock / "pid").read_text().strip()
        except FileNotFoundError:
            return False
        # A legacy writer may still be between mkdir and its first write.
        if not old_pid.isdecimal() or int(old_pid) <= 0:
            return False
        try:
            os.kill(int(old_pid), 0)
        except ProcessLookupError:
            shutil.rmtree(lock)
        else:
            return False

    owner.mkdir(exist_ok=True)
    (owner / "pid").write_text(pid + "\n")
    try:
        lock.symlink_to(owner)
    except FileExistsError:
        return False  # An older checkout won mkdir.
    return True


if not acquire(Path(sys.argv[1]), sys.argv[2]):
    sys.exit(75)
