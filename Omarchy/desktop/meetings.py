"""PipeWire and local file adapter for the Blood meetings window."""
import array
import codecs
import fcntl
import json
import os
import selectors
import subprocess
import sys
import tempfile
import termios
import threading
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


def listens(nodes, props):
    """Whether the app playing this also uses a microphone. Chromium records as "Chromium input", and a mute on
    the page never gets here, so this is only a hint: `paired` decides whose mute to follow."""
    pid = props.get("application.process.id")
    used = ((n.get("info") or {}).get("props", {}) for n in nodes if n.get("type") == "PipeWire:Interface:Node")
    return pid is not None and any(
        p.get("media.class") == "Stream/Input/Audio" and p.get("application.process.id") == pid for p in used)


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
            if mic:
                choice["name"] = props.get("node.name") or ""
            else:
                choice["pid"] = props.get("application.process.id") or 0
                companion = paired(nodes, props)
                if companion:
                    choice["follow"] = str(companion["info"]["props"]["object.serial"])
                if companion or listens(nodes, props) or props.get("media.role") in {"Communication", "Phone"}:
                    choice["call"] = True
            choices.append(choice)
    return choices


def family(pid):
    """A browser plays sound from a helper: its window belongs to a process above."""
    pids = []
    while pid and pid > 1 and pid not in pids:
        pids.append(pid)
        try:
            pid = int(Path(f"/proc/{pid}/stat").read_text().rpartition(")")[2].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return pids


def users(nodes):
    """Who uses a microphone or plays sound now, by stream, and whether Morse is recording a meeting. Never the sound."""
    found, recording = {}, False
    for node in nodes:
        if node.get("type") != "PipeWire:Interface:Node":
            continue
        info = node.get("info") or {}
        props = info.get("props", {})
        kind, pid = props.get("media.class"), props.get("application.process.id")
        if kind not in ("Stream/Input/Audio", "Stream/Output/Audio") or not isinstance(pid, int):
            continue
        if props.get("application.name") == "Morse":
            recording = recording or props.get("media.name") != "Dictation"
        elif info.get("state") == "running":
            user = found.setdefault(pid, {"pid": pid, "mic": [], "plays": []})
            user["mic" if kind == "Stream/Input/Audio" else "plays"].append(props.get("object.serial") or 0)
    return {"recording": recording, "users": [dict(u, pids=family(u["pid"])) for u in found.values()]}


def snapshot():
    data = subprocess.check_output(["pw-dump"], stderr=subprocess.DEVNULL, timeout=1.5)
    return json.loads(data)


def select(call, mic, follow="", pid=0, hears=0):
    nodes = snapshot()
    offered = {(s["id"], s["mic"]): s for s in sources(nodes)}
    chosen = {k: v for k, v in (("call", call), ("mic", mic)) if v}
    if not chosen or any((v, k == "mic") not in offered for k, v in chosen.items()):
        raise ValueError("Source unavailable")
    # Anything else there now could be another tab's.
    if pid and not any((u["pid"], u["plays"], u["mic"]) == (pid, [int(call or 0)], [hears]) for u in users(nodes)["users"]):
        raise ValueError("Not the call the user said yes to")
    if call and mic and offered[call, False].get("follow", "") != follow:
        raise ValueError("Call input changed")
    monitor = None
    if call and mic and follow:
        monitor = next(n["id"] for n in nodes if n.get("type") == "PipeWire:Interface:Node"
                       and str((n.get("info") or {}).get("props", {}).get("object.serial")) == follow)
    return chosen, monitor, CallSound(pid, int(call), hears) if pid else None


def leading_silence(elapsed, received):
    # Mono 16 kHz s16. Estimate the first sample from the first buffer's arrival.
    samples = int(elapsed * 16000) - received // 2
    return samples * 2 if samples >= 1600 else 0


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


def queued_bytes(fd):
    queued = array.array("i", [0])
    fcntl.ioctl(fd, termios.FIONREAD, queued)
    return queued[0]


class MuteGate:
    """A lost or unreadable node must not turn a muted mic back on."""
    def __init__(self, node_id, serial):
        self.node_id = node_id
        self.serial = serial
        self.muted = True
        self.confirmed_mute = False
        self.manual = False
        self.hold = 9600 if serial else 0

    def update(self, nodes):
        for node in nodes:
            if node.get("id") != self.node_id:
                continue
            info = node.get("info") or {}
            levels = info.get("params", {}).get("Props", [])
            known = (str(info.get("props", {}).get("object.serial")) == self.serial
                     and info.get("state") == "running" and bool(levels))
            self.muted = not (known and levels[0].get("mute") is False and not levels[0].get("softMute"))
            self.confirmed_mute = known and (levels[0].get("mute") is True or levels[0].get("softMute") is True)

    def apply(self, f, mic_fd=None):
        # Remove the tail already in flight when the mute notification arrived.
        if self.muted or self.manual:
            tail = min(f.tell(), 9600)
            f.seek(-tail, 1)
            f.write(bytes(tail))
            self.hold = 9600
            print("manual" if self.manual else "muted" if self.confirmed_mute else "unknown-mute", flush=True)
        else:
            if mic_fd is not None:
                self.hold = queued_bytes(mic_fd) + 9600
            print("live", flush=True)

    def filter(self, chunk):
        if self.muted or self.manual:
            return bytes(len(chunk))
        skip = min(len(chunk), self.hold)
        self.hold -= skip
        return bytes(skip) + chunk[skip:]


class CallSound:
    """Whether the call the user said yes to still uses a microphone (1) or plays (2), so its end can end the notes.
    It follows that call's own streams: another tab shares its process. `capture` does the telling."""
    def __init__(self, pid, plays, mic):
        self.pid, self.plays, self.mic = pid, plays, mic
        self.now = 3
        self.failed = 0
        self.done = threading.Event()

    def look(self, nodes):
        mine = [u for u in users(nodes)["users"] if u["pid"] == self.pid]
        self.failed = 0
        self.now = (1 if any(self.mic in u["mic"] for u in mine) else 0) + (2 if any(self.plays in u["plays"] for u in mine) else 0)

    def miss(self):
        # Not knowing for long can't keep a microphone on.
        self.failed += 1
        if self.failed >= 5:
            self.now = 0

    def watch(self):
        while True:
            try:
                self.look(snapshot())
            except (OSError, ValueError, subprocess.SubprocessError):
                self.miss()
            if self.done.wait(2):
                return


class Loud:
    """Says that someone could be heard, once in a while, so a recording nobody is in can end. Never what was heard."""
    EVERY = 30
    # 100 ms of 16 kHz mono.
    FRAME = 1600

    def __init__(self, level):
        self.floor = (level * 32768) ** 2 * self.FRAME
        self.sides = {}
        self.heard = False
        self.told = -self.EVERY

    def hear(self, side, chunk, now):
        if not self.floor:
            return
        # Half a sample, how loud this frame is so far, how much of it is left, and when it was last added to.
        half, energy, left, last = self.sides.get(side, (b"", 0, self.FRAME, now))
        if now - last > 1:
            # It paused. What came before has had its say.
            energy, left = 0, self.FRAME
        sound = half + chunk
        whole = len(sound) // 2 * 2
        samples = array.array("h", sound[:whole])
        at = 0
        while at < len(samples):
            part = samples[at:at + left]
            at += len(part)
            left -= len(part)
            energy += sum(s * s for s in part)
            loud = energy >= self.floor
            self.heard = self.heard or loud
            if loud or not left:
                energy, left = 0, self.FRAME
        self.sides[side] = sound[whole:], energy, left, now

    def due(self, now):
        if not self.heard or now - self.told < self.EVERY:
            return False
        self.heard = False
        self.told = now
        return True


def saved_highlights(command):
    """An empty list saves a plain meeting. EOF and discard save nothing."""
    if command == b"save\n":
        return []
    if not (command.startswith(b"save ") and command.endswith(b"\n")):
        return None
    marks = json.loads(command[5:])
    if not isinstance(marks, list):
        raise ValueError("Invalid highlights")
    for mark in marks:
        if not (isinstance(mark, dict) and type(mark.get("at")) is int and 0 <= mark["at"] < 2**64
                and isinstance(mark.get("voice", ""), str) and isinstance(mark.get("note", ""), str)):
            raise ValueError("Invalid highlight")
    return marks


class VoiceNotes:
    """One anonymous file per spoken note. No private samples in the meeting tracks."""
    def __init__(self, stack):
        self.stack = stack
        self.clips = []
        self.current = None

    def start(self, raw, mic_fd, offset):
        if self.current or not raw.isdigit() or len(raw) > 20 or int(raw) >= 2**64:
            print("voice-unavailable", flush=True)
            return
        self.skip = queued_bytes(mic_fd)
        self.skip += (offset + self.skip) % 2
        self.current = self.stack.enter_context(tempfile.TemporaryFile())
        self.clips.append((int(raw), self.current))
        print(f"voicing {int(raw)}", flush=True)

    def write(self, chunk):
        if self.current:
            self.current.write(chunk[self.skip:])
            self.skip = max(0, self.skip - len(chunk))

    def end(self):
        if self.current:
            self.current.truncate(self.current.tell() // 2 * 2)
            self.current = None
            print("voiced", flush=True)

    def attach(self, marks, transcribe):
        by_time = {mark["at"]: mark for mark in marks}
        complete = True
        for at, clip in self.clips:
            if at not in by_time:
                continue
            mark = by_time[at]
            try:
                lines = transcribe(clip).splitlines() if clip.seek(0, os.SEEK_END) else []
            except (OSError, UnicodeError, subprocess.SubprocessError):
                lines = []
            words = " ".join(line.partition("] ")[2] for line in lines).strip()
            if words:
                mark["voice"] = "\n".join(filter(None, (mark.get("voice"), words)))
            else:
                complete = False
        if not complete:
            print("voice-failed", flush=True)


def capture(chosen, audio, follow, monitor, voices, sound=None, loud=0.0):
    loud = Loud(loud)
    gate = MuteGate(monitor, follow)
    gate.muted = bool(follow)
    decoder = codecs.getincrementaldecoder("utf8")()
    pending = ""
    with ExitStack() as stack:
        told = None
        if sound:
            stack.callback(sound.done.set)
            threading.Thread(target=sound.watch, daemon=True).start()
        events = stack.enter_context(selectors.DefaultSelector())
        events.register(sys.stdin, selectors.EVENT_READ, None)
        if follow:
            watch = subprocess.Popen(["pw-dump", "-m", "-N", str(gate.node_id)], stdin=subprocess.DEVNULL,
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            stack.callback(stop, watch)
            events.register(watch.stdout, selectors.EVENT_READ, "watch")
        start = time.monotonic()
        mic_fd = None
        for side, serial in chosen.items():
            child = subprocess.Popen([
                "pw-record", "--target", serial, "-P",
                "{ node.dont-fallback=true node.dont-reconnect=true node.dont-move=true application.name=Morse }",
                "--raw", "--rate", "16000", "--channels", "1", "--format", "s16", "-",
            ], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            stack.callback(stop, child)
            events.register(child.stdout, selectors.EVENT_READ, side)
            if side == "mic":
                mic_fd = child.stdout.fileno()
        ready = False

        def ended():
            # Stop every source before waiting for the window's decision.
            voices.end()
            stack.close()
            print("ended", flush=True)
            while True:
                command = sys.stdin.buffer.raw.readline()
                if command.startswith(b"voice "):
                    print("voice-unavailable", flush=True)
                elif command not in (b"mute\n", b"unmute\n", b"end\n", b"done\n"):
                    return saved_highlights(command)

        deadline = time.monotonic() + 6
        while True:
            if not ready and time.monotonic() > deadline:
                raise TimeoutError
            if sound and sound.now != told:
                told = sound.now
                print(f"sound {told}", flush=True)
            if loud.due(time.monotonic()):
                print("loud", flush=True)
            for key, _ in events.select(0.25):
                if key.data is None:
                    command = sys.stdin.buffer.raw.readline()
                    if command.startswith(b"voice "):
                        if ready and mic_fd is not None and (gate.manual or gate.confirmed_mute):
                            voices.start(command[6:].strip(), mic_fd, audio["mic"].tell())
                        else:
                            print("voice-unavailable", flush=True)
                        continue
                    if command == b"done\n":
                        voices.end()
                        continue
                    if command in (b"mute\n", b"unmute\n") and "mic" in audio:
                        gate.manual = command == b"mute\n"
                        if not gate.manual:
                            voices.end()
                        gate.apply(audio["mic"], mic_fd)
                        continue
                    if ready and command == b"end\n":
                        return ended()
                    voices.end()
                    return saved_highlights(command) if ready else None
                chunk = os.read(key.fd, 65536)
                if key.data == "watch":
                    if not chunk:
                        events.unregister(key.fd)
                        voices.end()
                        gate.muted = True
                        gate.confirmed_mute = False
                        gate.apply(audio["mic"], mic_fd)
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
                        was = gate.muted, gate.confirmed_mute
                        gate.update(update)
                        if (was[0] and not gate.muted) or not (gate.manual or gate.confirmed_mute):
                            voices.end()
                        if (gate.muted, gate.confirmed_mute) != was:
                            gate.apply(audio["mic"], mic_fd)
                    continue
                if not chunk:
                    if not ready:
                        raise OSError("Audio unavailable")
                    return ended()
                # Before the mute: someone who talks to others in the room is still there.
                loud.hear(key.data, chunk, time.monotonic())
                if len(audio) > 1 and not audio[key.data].tell():
                    audio[key.data].write(bytes(leading_silence(time.monotonic() - start, len(chunk))))
                if key.data == "mic":
                    voices.write(chunk)
                    chunk = gate.filter(chunk)
                audio[key.data].write(chunk)
                if not ready and all(f.tell() for f in audio.values()):
                    ready = True
                    # 16 kHz mono PCM, two bytes per sample. Exclude setup time from the UI clock.
                    elapsed_ms = max(f.tell() for f in audio.values()) // 32
                    print(f"ready {elapsed_ms}", flush=True)


def app_home():
    return Path(os.environ.get("MORSE_HOME") or Path(__file__).resolve().parent)


def record(root, call, mic, follow="", pid=0, hears=0, loud=0.0):
    home = app_home()
    env = dict(os.environ, LD_LIBRARY_PATH=str(home / "lib"))
    env.setdefault("MORSE_MODEL", str(Path(os.environ.get("MORSE_MODELS", home)) / "cohere-nano.gguf"))
    if not Path(env["MORSE_MODEL"]).is_file():
        raise FileNotFoundError
    chosen, monitor, sound = select(call, mic, follow, int(pid), int(hears))
    began = datetime.now()
    with ExitStack() as stack:
        audio = {side: stack.enter_context(tempfile.TemporaryFile()) for side in chosen}
        voices = VoiceNotes(stack)
        root.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        # One recording at a time, whichever window started it.
        with open(root.parent / "recording.lock", "w") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                print("busy", flush=True)
                return
            marks = capture(chosen, audio, follow if monitor is not None else "", monitor, voices, sound, float(loud))
            if marks is None:
                return
        print("writing", flush=True)

        def transcribe(pcm):
            pcm.seek(0)
            return subprocess.check_output([home / "morse", "--meeting"], stdin=pcm, env=env,
                                           stderr=subprocess.DEVNULL).decode()

        tracks = {side: transcribe(f) for side, f in audio.items()}
        if marks:
            voices.attach(marks, transcribe)
            tracks["highlights"] = marks
        print(publish(root, tracks, began), flush=True)


def chunks(text, limit, keep_lines=False):
    parts, current = [], ""
    # Keep a marker, speaker and speech together whenever a turn fits one request.
    words = ((" ".join(line.split()) for line in text.splitlines() if line.strip())
             if keep_lines else text.split())
    for word in words:
        candidate = (current + " " + word).strip()
        if len(candidate.encode()) > limit and current:
            parts.append(current)
            current = ""
        if len(word.encode()) > limit:
            if not keep_lines:
                raise ValueError("Oversized word")
            parts.extend(chunks(word, limit))
            continue
        current = (current + " " + word).strip()
    if current:
        parts.append(current)
    return parts


def summarize(home, text, keep="", omit=""):
    model = Path(os.environ.get("MORSE_MODELS", home)) / "gemma.gguf"
    lib = str(home / "cleaner/lib")
    env = dict(os.environ, LD_LIBRARY_PATH=lib, MORSE_LLAMA_LIB=lib)
    env.pop("MORSE_HIGHLIGHT_GUIDANCE", None)
    room = 1900 - max(len(keep.encode()), len(omit.encode()))
    parts = chunks(text, room, keep_lines=bool(keep))
    if not parts:
        raise ValueError("Empty transcript")
    # Bound each pass. A response that hits context or output limits fails intact.
    for _ in range(6):
        if keep:
            env["MORSE_HIGHLIGHT_GUIDANCE"] = keep if len(parts) > 1 else omit
        output = subprocess.check_output([home / "cleaner/morse-cleaner", model, "--notes"],
                                         input=("\n".join(parts) + "\n").encode(), env=env,
                                         stderr=subprocess.DEVNULL, timeout=600)
        summaries = output.decode().splitlines()
        if len(summaries) != len(parts) or not all(s.strip() for s in summaries):
            raise ValueError("Incomplete summary")
        if len(parts) == 1:
            return summaries[0]
        parts = chunks("\n".join(summaries), room, keep_lines=bool(keep))
    raise ValueError("Transcript too large")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        if sys.argv[1] == "sources":
            print(json.dumps(sources(snapshot())))
        elif sys.argv[1] == "users":
            print(json.dumps(users(snapshot())))
        elif sys.argv[1] == "summary":
            if len(sys.argv) not in (2, 4):
                raise ValueError("Missing summary guidance")
            print(summarize(app_home(), sys.stdin.read(), *sys.argv[2:]))
        elif sys.argv[1] == "record":
            record(Path(sys.argv[2]), *sys.argv[3:])
    except (OSError, ValueError, subprocess.SubprocessError):
        sys.exit(1)
