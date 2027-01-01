"""Exercise the actual socket and process lifetime, without downloading weights."""
import ctypes
import os
from pathlib import Path
import tempfile
import time


clean = ctypes.CDLL("./cleaner-test.so").morse_ears_clean
clean.argtypes = [ctypes.c_char_p, ctypes.c_size_t] * 3
clean.restype = ctypes.c_int64


def request(home, text):
    raw = bytes(home)
    reply = ctypes.create_string_buffer(128)
    n = clean(raw, len(raw), text, len(text), reply, len(reply))
    return None if n < 0 else reply.raw[:n]


with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    (home / "openwhispr-small.gguf").touch()
    helper = home / "cleaner/morse-cleaner"
    helper.parent.mkdir()
    assert request(home, b"missing") is None
    helper.write_text("""#!/bin/sh
while read -r line; do
    case "$line" in
        exit) exit 1 ;;
        stall) exec /usr/bin/sleep 15 ;;
        *) echo "$$ $line" ;;
    esac
done
""")
    helper.chmod(0o700)
    first = request(home, b"hello").split()[0]
    assert request(home, b"bad\nframe") is None
    assert request(home, b"world") == first + b" world"
    assert request(home, b"exit") is None
    started = time.monotonic()
    assert request(home, b"stall") is None
    assert time.monotonic() - started < 7
    assert request(home, b"recovered").endswith(b" recovered")
    assert request(home, b"exit") is None
    models = home / "models"
    models.mkdir()
    (home / "openwhispr-small.gguf").rename(models / "openwhispr-small.gguf")
    assert request(home, b"missing") is None
    os.environ["MORSE_MODELS"] = str(models)
    assert request(home, b"packaged").endswith(b" packaged")
    assert request(home, b"exit") is None
