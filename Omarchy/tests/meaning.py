"""Run with a built Omarchy app directory and a local EmbeddingGemma 2 GGUF. No downloads."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


app = Path(sys.argv[1]).resolve()
model = Path(sys.argv[2]).resolve(strict=True)
with tempfile.TemporaryDirectory() as home:
    root = Path(home)
    env = dict(HOME=home, MORSE_HOME=str(app), MORSE_MODELS=home, PATH=os.environ["PATH"])
    meetings = root / ".local/state/morse/meetings"
    meetings.mkdir(parents=True)
    meeting = meetings / "2026-12-16 10.00.00-abcdef12.json"
    meeting.write_text(json.dumps({"call": "[18:42.0] Eleven months at the current burn."}))
    cache = Path(f"{meeting}.meaning")
    question = "when do we run out of money"

    def run(tool, mode, text="", status=0):
        p = subprocess.run([app / tool, mode], input=text, text=True, capture_output=True, env=env, timeout=30)
        assert not p.stderr and p.returncode == status, (tool, mode, p.returncode)
        return p.stdout

    words = json.loads(run("morse-command", "panel", question))
    assert not words
    run("morse-meaning", "index", status=1)
    assert list(meetings.iterdir()) == [meeting]
    (root / "embeddinggemma-2.gguf").symlink_to(model)
    run("morse-meaning", "index")
    assert cache.stat().st_mode & 0o777 == 0o600
    assert b"Eleven" not in cache.read_bytes()
    result = json.loads(run("morse-meaning", "query", question))
    assert result[0]["id"] == "abcdef12" and result[0]["excerpts"][0]["seconds"] == 1122
    assert not run("morse-meaning", "query", "hello " * 3000, status=1)
    assert not run("morse-command", "panel", "a" * 65537, status=1)
    original = cache.stat().st_mtime_ns
    assert not run("morse-meaning", "index")
    assert cache.stat().st_mtime_ns == original
    assert not run("morse-meaning", "query", "money", status=1)
    cache.write_bytes(cache.read_bytes()[:-1])
    assert json.loads(run("morse-meaning", "query", question)) == words
    run("morse-meaning", "index")
    assert json.loads(run("morse-meaning", "query", question)) == result
    meeting.write_text(json.dumps({"note": "Choose the dark blue icon."}))
    assert json.loads(run("morse-meaning", "query", question)) == words
    state = meetings / "meaning.state"
    state.write_text("off")
    assert not run("morse-meaning", "index", status=1)
    assert json.loads(run("morse-command", "panel", "dark blue"))[0]["id"] == "abcdef12"

    # Change the library after the worker takes its snapshot but before it can publish.
    cache.unlink()
    state.write_text("1")
    for change in ("clear and enable", "edit", "delete"):
        with (meetings / ".library.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            with subprocess.Popen([app / "morse-meaning", "index"], stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, env=env) as worker:
                try:
                    # Pause at publish, after the model has processed the meeting.
                    until = time.monotonic() + 15
                    while not any("->" in line and f" {worker.pid} " in line
                                  for line in Path("/proc/locks").read_text().splitlines()):
                        assert worker.poll() is None and time.monotonic() < until
                        time.sleep(.01)
                    if change == "clear and enable":
                        state.write_text("off")
                        state.write_text("2")
                    elif change == "edit":
                        meeting.write_text(json.dumps({"note": "The logo should be green."}))
                    else:
                        meeting.unlink()
                finally:
                    fcntl.flock(lock, fcntl.LOCK_UN)
                assert worker.communicate(timeout=30) == (b"", b"") and worker.returncode == 0
                assert not cache.exists(), change
    print("Local search, reuse, damaged data, opt-out, concurrent changes and word fallback passed")
