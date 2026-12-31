"""PipeWire and local file adapter for the Blood meetings window."""
import codecs
import json
import os
import selectors
import subprocess
import sys
import tempfile
import time
from contextlib import ExitStack
from datetime import datetime
from pathlib import Path


def paired(nodes, props):
    # Avoid app titles and URLs. A browser may have multiple calls or tabs.
    def matches(node, kind):
        p = (node.get("info") or {}).get("props", {})
        if node.get("type") != "PipeWire:Interface:Node" or p.get("media.class") != kind:
            return False
        if not props.get("application.name") or p.get("application.name") != props["application.name"]:
            return False
        pid = props.get("application.process.id")
        return pid is not None and p.get("application.process.id") == pid
    inputs = [n for n in nodes if matches(n, "Stream/Input/Audio")]
    if len(inputs) == 1 and sum(matches(n, "Stream/Output/Audio") for n in nodes) == 1:
        serial = inputs[0]["info"]["props"].get("object.serial")
        if isinstance(serial, int) and serial > 0 and "id" in inputs[0]:
            return inputs[0]


def sources(nodes):
    choices = []
    for node in nodes:
        if node.get("type") != "PipeWire:Interface:Node":
            continue
        props = (node.get("info") or {}).get("props", {})
        kind = props.get("media.class")
        serial = props.get("object.serial")
        if kind not in ("Audio/Source", "Stream/Output/Audio") or not isinstance(serial, int) or serial <= 0:
            continue
        mic = kind == "Audio/Source"
        name = props.get("node.description" if mic else "application.name") or props.get("node.name")
        if name:
            choice = {"id": str(serial), "label": " ".join(name.split())[:40], "mic": mic}
            if not mic:
                companion = paired(nodes, props)
                if companion:
                    choice["follow"] = str(companion["info"]["props"]["object.serial"])
                if companion or props.get("media.role") in {"Communication", "Phone"}:
                    choice["call"] = True
            choices.append(choice)
    return choices


def snapshot():
    data = subprocess.check_output(["pw-dump"], stderr=subprocess.DEVNULL, timeout=1.5)
    return json.loads(data)


def devices():
    return sources(snapshot())


def select(call, mic):
    offered = {(s["id"], s["mic"]) for s in devices()}
    chosen = {k: v for k, v in (("call", call), ("mic", mic)) if v}
    if not chosen or any((v, k == "mic") not in offered for k, v in chosen.items()):
        raise ValueError("Source unavailable")
    return chosen


def publish(root, tracks, began):
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=root, prefix=".saving-") as f:
        json.dump(tracks, f)
        f.flush()
        os.fsync(f.fileno())
        name = began.strftime("%Y-%m-%d %H.%M.%S-") + os.urandom(4).hex() + ".json"
        os.link(f.name, root / name)
    return name


def stop(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=1)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
    child.stdout.close()


class MuteGate:
    """A lost or unreadable node must not turn a muted mic back on."""
    def __init__(self, node_id, serial):
        self.node_id = node_id
        self.serial = serial
        self.muted = True
        self.manual = False
        self.hold = 0

    def update(self, nodes):
        for node in nodes:
            if node.get("id") != self.node_id:
                continue
            info = node.get("info") or {}
            levels = info.get("params", {}).get("Props", [])
            self.muted = not (
                str(info.get("props", {}).get("object.serial")) == self.serial
                and info.get("state") == "running" and levels
                and levels[0].get("mute") is False and not levels[0].get("softMute")
            )

    def apply(self, f):
        # Remove the tail already in flight when the mute notification arrived.
        if self.muted or self.manual:
            tail = min(f.tell(), 9600)
            f.seek(-tail, 1)
            f.write(bytes(tail))
            self.hold = 9600
            print("muted", flush=True)
        else:
            print("live", flush=True)

    def filter(self, chunk):
        if self.muted or self.manual:
            return bytes(len(chunk))
        skip = min(len(chunk), self.hold)
        self.hold -= skip
        return bytes(skip) + chunk[skip:]


def capture(chosen, audio, follow=""):
    gate = MuteGate(None, follow)
    gate.muted = bool(follow)
    decoder = codecs.getincrementaldecoder("utf8")()
    pending = ""
    with ExitStack() as stack:
        events = stack.enter_context(selectors.DefaultSelector())
        events.register(sys.stdin, selectors.EVENT_READ, None)
        if follow:
            nodes = snapshot()
            if not any(c["id"] == chosen.get("call") and c.get("follow") == follow for c in sources(nodes)):
                raise ValueError("Call input changed")
            gate.node_id = next(n["id"] for n in nodes if n.get("type") == "PipeWire:Interface:Node"
                                and str((n.get("info") or {}).get("props", {}).get("object.serial")) == follow)
            watch = subprocess.Popen(["pw-dump", "-m", "-N", str(gate.node_id)], stdin=subprocess.DEVNULL,
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            stack.callback(stop, watch)
            events.register(watch.stdout, selectors.EVENT_READ, "watch")
        for side, serial in chosen.items():
            child = subprocess.Popen([
                "pw-record", "--target", serial, "-P",
                "{ node.dont-fallback=true node.dont-reconnect=true node.dont-move=true application.name=Morse }",
                "--raw", "--rate", "16000", "--channels", "1", "--format", "s16", "-",
            ], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            stack.callback(stop, child)
            events.register(child.stdout, selectors.EVENT_READ, side)
        ready = False
        deadline = time.monotonic() + 6
        while True:
            if not ready and time.monotonic() > deadline:
                raise TimeoutError
            for key, _ in events.select(0.25):
                if key.data is None:
                    command = sys.stdin.buffer.raw.readline()
                    if command in (b"mute\n", b"unmute\n") and "mic" in audio:
                        gate.manual = command == b"mute\n"
                        gate.apply(audio["mic"])
                        continue
                    return ready and command == b"save\n"
                chunk = os.read(key.fd, 65536)
                if key.data == "watch":
                    if not chunk:
                        events.unregister(key.fd)
                        gate.muted = True
                        gate.apply(audio["mic"])
                        continue
                    pending += decoder.decode(chunk)
                    while pending.strip():
                        pending = pending.lstrip()
                        try:
                            update, end = json.JSONDecoder().raw_decode(pending)
                        except json.JSONDecodeError:
                            if len(pending) > 4_000_000:
                                raise ValueError("Audio monitor unavailable")
                            break
                        pending = pending[end:]
                        was = gate.muted
                        gate.update(update)
                        if gate.muted != was:
                            gate.apply(audio["mic"])
                    continue
                if not chunk:
                    if not ready:
                        raise OSError("Audio unavailable")
                    return True
                audio[key.data].write(gate.filter(chunk) if key.data == "mic" else chunk)
                if not ready and all(f.tell() for f in audio.values()):
                    ready = True
                    print("ready", flush=True)


def record(root, call, mic, follow=""):
    home = Path(os.environ["MORSE_HOME"])
    env = dict(os.environ, LD_LIBRARY_PATH=str(home / "lib"))
    env.setdefault("MORSE_MODEL", str(home / "cohere-nano.gguf"))
    if not Path(env["MORSE_MODEL"]).is_file():
        raise FileNotFoundError
    chosen = select(call, mic)
    began = datetime.now()
    with ExitStack() as stack:
        audio = {side: stack.enter_context(tempfile.TemporaryFile()) for side in chosen}
        if not capture(chosen, audio, follow if mic else ""):
            return
        print("writing", flush=True)
        tracks = {}
        for side, f in audio.items():
            f.seek(0)
            result = subprocess.check_output([home / "morse", "--meeting"], stdin=f, env=env,
                                             stderr=subprocess.DEVNULL)
            tracks[side] = result.decode()
        print(publish(root, tracks, began), flush=True)


def chunks(text, limit):
    parts, current = [], ""
    for word in text.split():
        candidate = (current + " " + word).strip()
        if len(candidate.encode()) > limit and current:
            parts.append(current)
            current = ""
        if len(word.encode()) > limit:
            raise ValueError("Oversized word")
        current = (current + " " + word).strip()
    if current:
        parts.append(current)
    return parts


def summarize(home, text):
    model = os.environ.get("MORSE_GEMMA", home / "gemma.gguf")
    lib = str(home / "cleaner/lib")
    env = dict(os.environ, LD_LIBRARY_PATH=lib, MORSE_LLAMA_LIB=lib)
    parts = chunks(text, 1900)
    if not parts:
        raise ValueError("Empty transcript")
    # Bound each pass. A response that hits context or output limits fails intact.
    for _ in range(6):
        output = subprocess.check_output([home / "cleaner/morse-cleaner", model, "--notes"],
                                         input=("\n".join(parts) + "\n").encode(), env=env,
                                         stderr=subprocess.DEVNULL, timeout=600)
        summaries = output.decode().splitlines()
        if len(summaries) != len(parts) or not all(s.strip() for s in summaries):
            raise ValueError("Incomplete summary")
        if len(parts) == 1:
            return summaries[0]
        parts = chunks(" ".join(summaries), 1900)
    raise ValueError("Transcript too large")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        if sys.argv[1] == "sources":
            print(json.dumps(devices()))
        elif sys.argv[1] == "summary":
            print(summarize(Path(os.environ["MORSE_HOME"]), sys.stdin.read()))
        elif sys.argv[1] == "record":
            record(Path(sys.argv[2]), *sys.argv[3:])
    except (OSError, ValueError, subprocess.SubprocessError):
        sys.exit(1)
