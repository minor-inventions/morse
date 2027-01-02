"""Exercise the Linux recording adapter with synthetic streams only."""
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import ExitStack, redirect_stdout
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "desktop"))
import meetings


def node(kind, serial):
    return {"type": "PipeWire:Interface:Node", "info": {"props": {
        "media.class": kind, "object.serial": serial, "node.name": "test",
        "application.name": "App", "application.process.id": 333, "media.name": "private title",
    }}}


class Recording(unittest.TestCase):
    def test_never_offers_a_whole_output_or_window_title(self):
        nodes = [node("Audio/Sink", 22), node("Audio/Source", 53), node("Stream/Output/Audio", 77)]
        self.assertEqual(meetings.sources(nodes), [
            {"id": "53", "label": "test", "mic": True, "name": "test"},
            {"id": "77", "label": "App", "mic": False, "pid": 333},
        ])

    def test_a_browser_that_listens_may_be_in_a_call_but_its_mute_is_unknown(self):
        # As Chromium shows up in a call.
        plays, hears = node("Stream/Output/Audio", 77), node("Stream/Input/Audio", 78)
        plays["info"]["props"]["application.name"] = "Chromium"
        hears["info"]["props"]["application.name"] = "Chromium input"
        self.assertEqual(meetings.sources([plays, hears]), [{"id": "77", "label": "Chromium", "mic": False, "pid": 333, "call": True}])
        hears["info"]["props"]["application.process.id"] = 334
        self.assertEqual(meetings.sources([plays, hears]), [{"id": "77", "label": "Chromium", "mic": False, "pid": 333}])

    def test_who_uses_the_sound_leaves_out_morse_and_what_is_paused(self):
        plays, hears = node("Stream/Output/Audio", 77), node("Stream/Input/Audio", 78)
        hears["info"]["state"] = "running"
        plays["info"]["state"] = "suspended"
        hears["info"]["props"]["application.process.id"] = plays["info"]["props"]["application.process.id"] = os.getpid()
        found = meetings.users([plays, hears])
        self.assertEqual([(u["mic"], u["plays"]) for u in found["users"]], [([78], [])])
        self.assertEqual(found["users"][0]["pids"][:2], [os.getpid(), os.getppid()])
        for name, recording in (("Dictation", False), ("-", True)):
            hears["info"]["props"].update({"application.name": "Morse", "media.name": name})
            self.assertEqual(meetings.users([plays, hears]), {"recording": recording, "users": []})

    def test_notes_end_with_their_own_call_whatever_else_the_browser_plays(self):
        def nodes(*streams):
            found = [node(f"Stream/{kind}/Audio", serial) for kind, serial in streams]
            for n in found:
                n["info"]["state"] = "running"
            return found
        call = meetings.CallSound(333, 77, 78)
        for streams, now in (([("Input", 78), ("Output", 77), ("Output", 90)], 3), ([("Input", 78), ("Output", 90)], 1),
                             ([("Input", 91), ("Output", 90)], 0), ([("Output", 77)], 2)):
            call.look(nodes(*streams))
            self.assertEqual(call.now, now)
        for now in (2, 2, 2, 2, 0):
            call.miss()
            self.assertEqual(call.now, now)

    def test_only_one_recording_at_a_time(self):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "cohere-nano.gguf").touch()
            with patch.dict(os.environ, MORSE_HOME=folder, MORSE_MODELS=folder), \
                    patch.object(meetings, "snapshot", return_value=[node("Audio/Source", 77)]), \
                    patch.object(meetings, "capture") as capture, patch("builtins.print") as said, \
                    open(Path(folder) / "recording.lock", "w") as other:
                meetings.fcntl.flock(other, meetings.fcntl.LOCK_EX)
                meetings.record(Path(folder) / "meetings", "", "77")
                capture.assert_not_called()
                said.assert_called_once_with("busy", flush=True)

    def test_someone_to_hear_is_said_now_and_then(self):
        quiet, talk = (meetings.array.array("h", [level] * 1600).tobytes() for level in (150, -250))
        loud = meetings.Loud(0.006)
        loud.hear("mic", quiet, 1)
        self.assertFalse(loud.due(1))
        # A short word in a long read, which arrives in odd pieces.
        sound = quiet * 2 + talk + quiet * 9
        loud.hear("mic", sound[:7001], 2)
        loud.hear("call", quiet, 2)
        loud.hear("mic", sound[7001:], 2)
        self.assertTrue(loud.due(2))
        self.assertFalse(loud.due(3))
        # Said too soon to tell again, and then nothing more comes.
        loud.hear("call", talk, 4)
        self.assertFalse(loud.due(31.9))
        self.assertTrue(loud.due(32))
        self.assertFalse(loud.due(90))
        # In pieces shorter than what's judged, and never one side's with the other's.
        loud.hear("mic", talk[:1600], 100)
        loud.hear("call", talk[:1600], 100)
        self.assertFalse(loud.due(100))
        loud.hear("mic", talk[1600:], 100.1)
        self.assertTrue(loud.due(100.1))
        off = meetings.Loud(0)
        off.hear("mic", talk, 1)
        self.assertFalse(off.due(1))

    def test_what_was_heard_before_a_pause_counts_once(self):
        quiet, talk = (meetings.array.array("h", [level] * 1600).tobytes() for level in (150, -250))
        # It pauses just before a frame is whole, just after, or halfway, and goes on quietly much later.
        for sound, heard in ((talk[:3072], True), (talk + talk[:1000], True), (talk * 2 + talk[:3072], True),
                             (talk[:1600], False), (talk[:1801], False)):
            loud = meetings.Loud(0.006)
            loud.hear("mic", sound, 0)
            self.assertEqual(loud.due(0), heard)
            loud.hear("mic", (talk if len(sound) % 2 else b"")[1:2] + quiet * 3, 590)
            self.assertFalse(loud.due(590))
        # Nor does the rest of a frame that was loud already, without a pause.
        loud = meetings.Loud(0.006)
        loud.hear("mic", talk[:3072], 0)
        self.assertTrue(loud.due(0))
        loud.hear("mic", quiet, 0.1)
        self.assertFalse(loud.due(40))
        # Half a sample stays what it was: this one is 7,935 and loud by itself once whole.
        loud = meetings.Loud(0.006)
        loud.hear("mic", talk[:3072] + b"\xff", 0)
        self.assertTrue(loud.due(0))
        loud.hear("mic", b"\x1e" + bytes(3198), 40)
        self.assertTrue(loud.due(40))

    def test_an_accepted_call_must_still_be_the_same_app(self):
        def nodes(*streams, state="running"):
            found = [node(f"Stream/{kind}/Audio", serial) for kind, serial in streams]
            for n in found:
                n["info"]["state"] = state
            return found
        call = [("Input", 78), ("Output", 77)]
        with patch.object(meetings, "snapshot", return_value=nodes(*call)):
            self.assertEqual(meetings.select("77", "", "", 333, 78)[0], {"call": "77"})
            for pid, hears in ((334, 78), (333, 79)):
                with self.assertRaises(ValueError):
                    meetings.select("77", "", "", pid, hears)
        for now in (nodes(*call, ("Output", 90)), nodes(*call, ("Input", 91)), nodes(*call, state="suspended")):
            with patch.object(meetings, "snapshot", return_value=now), self.assertRaises(ValueError):
                meetings.select("77", "", "", 333, 78)

    def test_gone_or_changed_source_fails_before_recording(self):
        with patch.object(meetings, "snapshot", return_value=[node("Audio/Source", 77)]):
            for call, mic in [("77", ""), ("78", "77"), ("", "")]:
                with self.assertRaises(ValueError):
                    meetings.select(call, mic)
            self.assertEqual(meetings.select("", "77")[0], {"mic": "77"})

    def test_pairing_must_still_match_when_capture_begins(self):
        nodes = [node("Stream/Output/Audio", 50), node("Audio/Source", 52)]
        app = node("Stream/Input/Audio", 51)
        app["id"] = 42
        with patch.object(meetings, "snapshot", return_value=nodes):
            with self.assertRaises(ValueError):
                meetings.select("50", "52", "51")
            nodes.append(app)
            with self.assertRaises(ValueError):
                meetings.select("50", "52")
            self.assertEqual(meetings.select("50", "52", "51")[1], 42)
            self.assertEqual(meetings.select("50", "")[0], {"call": "50"})

    def test_uninstall_keeps_meetings_when_state_and_app_share_a_folder(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            data = home / ".local/share"
            app = data / "morse"
            saved = meetings.publish(app / "meetings", {"note": "Keep me"}, datetime.now())
            (app / "morse").touch()
            for name in ("systemctl", "omarchy-default-dictation"):
                tool = home / name
                tool.write_text("#!/bin/sh\nexit 0\n")
                tool.chmod(0o700)
            env = dict(HOME=folder, XDG_STATE_HOME=str(data), XDG_DATA_HOME=str(data),
                       XDG_CONFIG_HOME=str(home / ".config"), PATH=folder + ":/usr/bin")
            subprocess.run([Path(__file__).resolve().parents[1] / "install.sh", "--remove"],
                           env=env, check=True, stdout=subprocess.DEVNULL)
            self.assertFalse((app / "morse").exists())
            self.assertEqual(json.loads((app / "meetings" / saved).read_text()), {"note": "Keep me"})

    def test_notes_are_private_and_audio_is_not_in_the_library(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "meetings"
            name = meetings.publish(root, {"call": "[0:00.0] Hello"}, datetime(2026, 12, 31, 9, 30))
            self.assertTrue(name.startswith("2026-12-31 09.30.00-"))
            self.assertEqual(list(root.iterdir()), [root / name])
            self.assertEqual(root.stat().st_mode & 0o777, 0o700)
            self.assertEqual((root / name).stat().st_mode & 0o777, 0o600)

    def test_record_stop_discard_and_window_close(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            library = home / "library"
            (home / "cohere-nano.gguf").touch()
            nodes = [node("Audio/Source", 11), node("Stream/Output/Audio", 12)]
            programs = {
                "pw-dump": "print(" + repr(json.dumps(nodes)) + ")",
                "pw-record": """import os, sys, time
assert sys.argv[1] == '--target'
assert 'node.dont-fallback=true' in sys.argv[4] and 'node.dont-reconnect=true' in sys.argv[4]
if os.getenv("END") and sys.argv[2] == "11": time.sleep(.2)
os.write(1, sys.argv[2].encode())
if os.getenv("END"):
    while not os.path.exists(os.environ["END"]): time.sleep(.01)
else:
    time.sleep(10)""",
                "morse": """import os, sys
assert sys.argv[1] == '--meeting'
data = sys.stdin.buffer.read()
marker = data.lstrip(bytes(1))
if os.getenv("END") and marker == b"11": assert len(data) >= 3200
print('[0:00.0] Track ' + marker.decode())""",
            }
            for name, body in programs.items():
                path = home / name
                path.write_text("#!" + sys.executable + "\n" + body + "\n")
                path.chmod(0o700)
            env = dict(os.environ, PATH=folder, MORSE_HOME=folder, MORSE_MODEL=str(home / "cohere-nano.gguf"))
            for action in ("discard", "", "save"):
                with subprocess.Popen([sys.executable, "-I", meetings.__file__, "record", str(library), "12", "11"],
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env) as p:
                    self.assertRegex(p.stdout.readline(), r"^ready \d+\n$")
                    output, _ = p.communicate(action + "\n" if action else "", timeout=5)
                    self.assertEqual(p.returncode, 0)
                if action != "save":
                    self.assertFalse(library.exists())
            self.assertTrue(output.startswith("writing\n"))
            # The window ends it, and the user decides. A second end isn't an answer.
            with subprocess.Popen([sys.executable, "-I", meetings.__file__, "record", str(library), "12", "11"],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env) as p:
                self.assertRegex(p.stdout.readline(), r"^ready \d+\n$")
                p.stdin.write("end\n")
                p.stdin.flush()
                self.assertEqual(p.stdout.readline(), "ended\n")
                output, _ = p.communicate("end\nsave\n", timeout=5)
                self.assertTrue(output.startswith("writing\n"))
            (library / output.splitlines()[-1]).unlink()
            saved, = library.iterdir()
            self.assertEqual(json.loads(saved.read_text()), {"mic": "[0:00.0] Track 11\n", "call": "[0:00.0] Track 12\n"})

            for mic in ("", "11"):
                with subprocess.Popen([sys.executable, "-I", meetings.__file__, "record", str(library), "12", mic],
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env) as p:
                    self.assertRegex(p.stdout.readline(), r"^ready \d+\n$")
                    output, _ = p.communicate("voice 20\nsave\n", timeout=5)
                    self.assertTrue(output.startswith("voice-unavailable\nwriting\n"))
                    file = library / output.splitlines()[-1]
                    self.assertNotIn("highlights", json.loads(file.read_text()))
                    file.unlink()

            marks = [{"at": 752, "strength": 490, "note": "Private 🧭\nFollow up", "voice": "", "line": 0}]
            for prefix in ("", "end\n"):
                with subprocess.Popen([sys.executable, "-I", meetings.__file__, "record", str(library), "12", "11"],
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env) as p:
                    self.assertRegex(p.stdout.readline(), r"^ready \d+\n$")
                    output, _ = p.communicate(prefix + "save " + json.dumps(marks) + "\n", timeout=5)
                    self.assertEqual(p.returncode, 0)
                    self.assertIn("writing\n", output)
                    self.assertNotIn("Private", output)
                file = library / output.splitlines()[-1]
                self.assertEqual(json.loads(file.read_text()), {**json.loads(saved.read_text()), "highlights": marks})
                file.unlink()

            for command in ("discard", "", "save"):
                end = home / ("end-" + command)
                with subprocess.Popen([sys.executable, "-I", meetings.__file__, "record", str(library), "12", "11"],
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                                      env=dict(env, END=str(end))) as p:
                    self.assertRegex(p.stdout.readline(), r"^ready \d+\n$")
                    end.touch()
                    self.assertEqual(p.stdout.readline(), "ended\n")
                    output, _ = p.communicate(command + "\n" if command else "", timeout=5)
                    self.assertEqual(p.returncode, 0)
                    self.assertEqual(output.startswith("writing"), command == "save")
                    self.assertEqual(len(list(library.glob("*.json"))), 2 if command == "save" else 1)

    def voice_recording(self, steps, replies=(), follow=False):
        # Real pipe reads with controlled arrivals. Bytes are mic input, booleans are
        # PipeWire mute changes, strings are commands and tuples queue sound for later.
        with ExitStack() as stack:
            folder = stack.enter_context(tempfile.TemporaryDirectory())
            root = Path(folder) / "meetings"
            model = Path(folder) / "test-model"
            model.touch()
            pipes = {}
            children = []
            for side in (["watch", "mic"] if follow else ["mic"]):
                r, w = os.pipe()
                children.append(Mock(stdout=stack.enter_context(os.fdopen(r, "rb"))))
                pipes[side] = (r, stack.enter_context(os.fdopen(w, "wb", buffering=0)))
            stream = io.BytesIO("".join(s + "\n" for s in steps if isinstance(s, str)).encode())

            def events():
                for step in steps:
                    if isinstance(step, str):
                        yield [(SimpleNamespace(data=None), 0)]
                        continue
                    if isinstance(step, tuple):
                        pipes["mic"][1].write(step[0])
                        continue
                    side = "mic"
                    if isinstance(step, bool):
                        side = "watch"
                        app = node("Stream/Input/Audio", 71)
                        app["id"] = 30
                        app["info"].update(state="running", params={"Props": [{"mute": step}]})
                        step = json.dumps([app]).encode()
                    fd, feed = pipes[side]
                    feed.write(step)
                    yield [(SimpleNamespace(fd=fd, data=side), 0)]

            sent = []
            results = iter(replies)

            def transcribe(args, stdin, **kwargs):
                sent.append(stdin.read())
                result = next(results)
                if isinstance(result, Exception):
                    raise result
                return result

            stack.enter_context(patch.dict(os.environ, MORSE_MODEL=str(model)))
            selected = ({"mic": "11"}, 30 if follow else None, None)
            stack.enter_context(patch.object(meetings, "select", return_value=selected))
            stack.enter_context(patch.object(meetings.sys, "stdin", SimpleNamespace(buffer=SimpleNamespace(raw=stream))))
            selector = stack.enter_context(patch.object(meetings.selectors, "DefaultSelector"))
            selector.return_value.__enter__.return_value.select.side_effect = events()
            stack.enter_context(patch.object(meetings.subprocess, "Popen", side_effect=children))
            stack.enter_context(patch.object(meetings.subprocess, "check_output", side_effect=transcribe))
            with redirect_stdout(io.StringIO()) as output:
                meetings.record(root, "", "11", "71" if follow else "")
            lines = output.getvalue().splitlines()
            if not root.exists():
                return lines, sent, None
            record, = root.iterdir()
            self.assertEqual(lines[-1], record.name)
            return lines[:-1], sent, json.loads(record.read_text())

    def test_spoken_notes_never_enter_the_shared_mic_or_transcript(self):
        mark = dict(at=1000, strength=600, note="My reminder", voice="", line=0)
        lines, sent, saved = self.voice_recording([
            b"00", "mute", (b"earlier!",), "voice 1000", b"first!", "done", b"unused",
            "voice 1000", b"next", (b"queued",), "unmute", b"!!", "save " + json.dumps([mark]),
        ], [b"", b"[0:01.0-0:02.0] First thought.\n[0:02.2-0:03.0] Still private.\n", b"[0:01.0] Next thought.\n"])
        self.assertEqual(sent, [bytes(34), b"first!", b"next"])
        self.assertEqual(lines, ["ready 0", "manual", "voicing 1000", "voiced", "voicing 1000", "voiced", "live", "writing"])
        mark["voice"] = "First thought. Still private.\nNext thought."
        self.assertEqual(saved, {"mic": "", "highlights": [mark]})

    def test_only_confirmed_pipewire_mute_can_begin_a_note_and_unmute_ends_it(self):
        mark = dict(at=0, strength=250, note="", voice="", line=0)
        lines, sent, saved = self.voice_recording([
            b"00", "voice 0", True, "voice 0", b"word", False, b"!!", "save " + json.dumps([mark]),
        ], [b"", b"[0:01.0] Private.\n"], follow=True)
        self.assertEqual(lines, ["ready 0", "voice-unavailable", "muted", "voicing 0", "voiced", "live", "writing"])
        self.assertEqual(sent, [bytes(8), b"word"])
        self.assertEqual(saved["highlights"][0]["voice"], "Private.")

    def test_while_manually_muted_a_repeated_pipewire_update_does_not_stop_a_note(self):
        mark = dict(at=0, strength=250, note="", voice="", line=0)
        lines, sent, saved = self.voice_recording([
            b"00", False, "mute", "voice 0", False, b"word", "end", "save " + json.dumps([mark]),
        ], [b"", b"[0:01.0] Private.\n"], follow=True)
        self.assertEqual(lines[-3:], ["voiced", "ended", "writing"])
        self.assertEqual(sent, [bytes(6), b"word"])
        self.assertEqual(saved["highlights"][0]["voice"], "Private.")

    def test_no_transcription_when_discarding_an_active_note(self):
        lines, sent, saved = self.voice_recording([b"00", "mute", "voice 0", b"word", "discard"])
        self.assertEqual(lines[-2:], ["voicing 0", "voiced"])
        self.assertEqual(sent, [])
        self.assertIsNone(saved)

    def test_a_failed_voice_note_keeps_the_transcript_and_other_notes(self):
        mark = dict(at=5, strength=250, note="Typed", voice="", line=0)
        lines, sent, saved = self.voice_recording([
            b"00", "mute", "voice 5", b"word", "done", "voice 5", b"next", "save " + json.dumps([mark]),
        ], [b"Public", subprocess.CalledProcessError(1, "morse"), b"[0:00.0] Next thought."])
        self.assertEqual(lines[-3:], ["voiced", "writing", "voice-failed"])
        self.assertEqual(sent, [bytes(10), b"word", b"next"])
        mark["voice"] = "Next thought."
        self.assertEqual(saved, {"mic": "Public", "highlights": [mark]})

    def test_recording_clock_starts_at_the_first_audio_buffer(self):
        lines, _, _ = self.voice_recording([bytes(3200), "discard"])
        self.assertEqual(lines[0], "ready 100")

    def test_delayed_track_starts_on_common_clock(self):
        self.assertEqual(meetings.leading_silence(1.25, 8000), 32000)
        self.assertEqual(meetings.leading_silence(0.01, 3200), 0)

    def test_call_monitor_rejects_ambiguous_streams_and_fails_closed(self):
        call = node("Stream/Output/Audio", 70)
        app = node("Stream/Input/Audio", 71)
        app["id"] = 30
        app["info"]["state"] = "running"
        app["info"]["params"] = {"Props": [{"mute": False}]}
        self.assertNotIn("follow", meetings.sources([call])[0])
        self.assertEqual(meetings.sources([call, app])[0]["follow"], "71")
        self.assertNotIn("follow", meetings.sources([call, app, app])[0])
        gate = meetings.MuteGate(30, "71")
        self.assertTrue(gate.muted)
        gate.update([app])
        self.assertFalse(gate.muted)
        self.assertEqual(gate.filter(b"pending"), bytes(7))
        app["info"]["params"]["Props"][0]["mute"] = True
        gate.update([app])
        self.assertTrue(gate.muted)
        app["info"]["params"]["Props"][0]["mute"] = False
        gate.update([app])
        self.assertFalse(gate.muted)
        gate.update([{"id": 30, "info": None}])
        self.assertTrue(gate.muted)

    def test_silenced_while_unknown_does_not_offer_voice_notes(self):
        gate = meetings.MuteGate(30, "71")
        output = io.StringIO()
        with redirect_stdout(output):
            gate.apply(io.BytesIO())
            gate.confirmed_mute = True
            gate.apply(io.BytesIO())
            gate.manual = True
            gate.apply(io.BytesIO())
        self.assertEqual(output.getvalue().splitlines(), ["unknown-mute", "muted", "manual"])

    def test_mute_erases_pending_audio_and_holds_back_unmute(self):
        gate = meetings.MuteGate(30, "71")
        with redirect_stdout(io.StringIO()):
            pcm = io.BytesIO()
            pcm.write(b"a" * 16000)
            gate.apply(pcm)
            self.assertEqual(pcm.getvalue(), b"a" * 6400 + bytes(9600))
            self.assertEqual(gate.filter(b"secret"), bytes(6))
            gate.muted = False
            gate.manual = True
            self.assertEqual(gate.filter(b"private"), bytes(7))
            gate.manual = False
            self.assertEqual(gate.filter(b"b" * 10000), bytes(9600) + b"b" * 400)

    def test_incomplete_and_ambiguous_metadata_do_not_offer_mute_sync(self):
        call = node("Stream/Output/Audio", 11)
        app = node("Stream/Input/Audio", 12)
        app["id"] = 20
        call["info"]["props"]["media.role"] = "Communication"
        del app["info"]["props"]["object.serial"]
        choice, = meetings.sources([call, app, {"type": call["type"], "info": None}])
        self.assertTrue(choice["call"])
        self.assertNotIn("follow", choice)
        app["info"]["props"]["object.serial"] = 12
        del app["info"]["props"]["application.process.id"]
        self.assertNotIn("follow", meetings.sources([call, app])[0])

    def test_unmute_silences_the_whole_pending_pipe_plus_guard(self):
        gate = meetings.MuteGate(None, "")
        gate.muted = False
        r, w = os.pipe()
        with os.fdopen(r, 'rb') as source, os.fdopen(w, "wb", buffering=0) as sink:
            sink.write(b"x" * 512)
            with redirect_stdout(io.StringIO()):
                gate.apply(io.BytesIO(), source.fileno())
            self.assertEqual(gate.filter(source.read(512) + b"a" * 9602), bytes(10112) + b"aa")

    def test_summary_requires_a_result_for_every_chunk(self):
        with patch.object(meetings.subprocess, "check_output", return_value=b"single reply\n"):
            with self.assertRaises(ValueError):
                meetings.summarize(Path("/unused"), "test " * 500)

    def test_summary_passes_keep_then_omit_marker_guidance_outside_the_transcript(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            (home / "cleaner").mkdir()
            tool = home / "cleaner/morse-cleaner"
            tool.write_text("#!" + sys.executable + "\n" + """
import os, sys
lines = sys.stdin.read().splitlines()
guide = os.getenv("MORSE_HIGHLIGHT_GUIDANCE", "")
assert sys.argv[2:] == ["--notes"]
assert all("Guidance" not in line for line in lines)
if len(lines) > 1:
    assert guide == "Keep Guidance"
    assert lines[-1] == "[highlight ++] Them: Ship on Friday."
    for _ in lines:
        print("Condensed.")
elif lines == ["Condensed. Condensed."]:
    assert guide == "Omit Guidance"
    print("Friday.")
else:
    assert not guide and lines == ["Unmarked."]
    print("Plain.")
""")
            tool.chmod(0o700)
            env = dict(os.environ, MORSE_HOME=folder, MORSE_HIGHLIGHT_GUIDANCE="unexpected inherited setting")
            args = [sys.executable, "-I", meetings.__file__, "summary"]
            marked = "test " * 374 + "\n[highlight ++] Them: Ship on Friday."
            output = subprocess.check_output(args + ["Keep Guidance", "Omit Guidance"], input=marked, text=True, env=env)
            self.assertEqual(output, "Friday.\n")
            self.assertEqual(subprocess.check_output(args, input="Unmarked.", text=True, env=env), "Plain.\n")

    def test_chunking_never_drops_tail_or_splits_utf8(self):
        text = "Tomorrow 🧭 " * 700 + "Sam signs on Friday."
        parts = meetings.chunks(text, 850)
        self.assertEqual(" ".join(parts), text.strip())
        self.assertTrue(all(len(p.encode()) <= 850 for p in parts))


if __name__ == "__main__":
    unittest.main()
