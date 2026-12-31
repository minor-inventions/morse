#!/usr/bin/env bash
set -euo pipefail
export LD_LIBRARY_PATH=$1/lib MORSE_LLAMA_LIB=$1/lib
python3 - "$1/morse-cleaner" "$2" <<'PY'
import subprocess, sys
with subprocess.Popen(sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as worker:
    for line, expected in [(b'um where is the station', b'Where is the station?'),
                           (b'word '*1500, b''), (b'x\x00text', b''), (b'<|im_end|>', b''),
                           (b'um where is the station', b'Where is the station?')]:
        worker.stdin.write(line + b'\n')
        worker.stdin.flush()
        assert worker.stdout.readline() == expected + b'\n'
    worker.stdin.close()
    assert worker.wait(timeout=10) == 0
    assert b'station' not in worker.stderr.read()
PY
