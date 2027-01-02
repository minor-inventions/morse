"""Temporary Hyprland shortcuts for a single recording. EOF ends the session."""
import os
import re
import select
import signal
import subprocess
import sys
import tempfile
import time


def letters(env):
    def key(name, default):
        value = env.get(name, default).strip()
        return value.upper() if re.fullmatch("[A-Za-z]", value) else ""
    mark = key("MORSE_HIGHLIGHT_KEY", "B")
    note = key("MORSE_QUICK_NOTE_KEY", "N")
    return mark, note if note != mark else ""


def counts(listing, shortcuts):
    # Match Omarchy's menu. Hyprland 0.56 can emit malformed JSON for binds.
    blocks = re.split(r"^bind[a-z]*\n", listing, flags=re.M)[1:]
    if not blocks:
        return None
    found = [0, 0]
    for block in blocks:
        values = dict(re.findall(r"^\t(modmask|key|keycode): (.*)$", block, re.M))
        if not values.get("modmask", "").isdigit() or "key" not in values:
            return None
        if int(values["modmask"]) != 5:  # Ctrl + Shift
            continue
        name = values["key"].rsplit("+", 1)[-1].strip().upper()
        for i, letter in enumerate(shortcuts):
            # Key codes depend on the active layout. Don't claim a key if we can't tell.
            if name == letter or name.startswith("CODE:") or values.get("keycode", "0") != "0":
                found[i] += 1
    return tuple(found)


# Omarchy's selection shortcuts use set_enabled too. Removing a handle on
# Hyprland 0.56 removes *every* binding on its chord, even someone else's.
def install(path, shortcuts, occupied):
    mark, note = shortcuts
    b, n = occupied
    return f"""
    local path = "{path}"
    local state = _G.morse_meeting_keys or {{ slots = {{}} }}
    _G.morse_meeting_keys = state
    local function alive(slot)
        return slot and tostring(slot.handle) ~= "HL.Keybind(expired)"
    end
    if state.path and state.path ~= path then
        local owner = state.owner and io.open(state.owner, "r")
        if owner then owner:close() return end
    end
    if state.stop then state.stop() end
    state.path = path
    state.stop = function()
        if state.path ~= path then return end
        for _, slot in pairs(state.slots) do
            if alive(slot) then slot.handle:set_enabled(false) end
            slot.event = nil
        end
        if state.timer then state.timer:set_enabled(false) end
        state.path = nil
        state.stop = nil
    end
    local function emit(key)
        local file = io.open(path, "r+")
        if not file then state.stop() return end
        file:seek("end")
        file:write(key)
        file:close()
    end
    if not state.timer then
        state.timer = hl.timer(function()
            if not state.path then return end
            local owner = io.open(state.owner, "r")
            if not owner then state.stop() return end
            owner:close()
            state.emit(".")
        end, {{ type = "repeat", timeout = 1000 }})
    end
    state.timer:set_enabled(true)
    state.owner = "/proc/{os.getpid()}/stat"
    state.emit = emit
    local function add(letter, count, code, bit)
        if letter == "" then return 0 end
        local chord = "CTRL + SHIFT + " .. letter
        local slot = state.slots[chord]
        if not alive(slot) then
            if count ~= 0 then return 0 end
            slot = {{}}
            slot.handle = hl.bind(chord, function()
                if slot.event then state.emit(slot.event) end
            end)
            if not slot.handle then return 0 end
            state.slots[chord] = slot
        elseif count > 1 then return 0 end
        slot.event = code
        slot.handle:set_enabled(true)
        return bit
    end
    emit(tostring(add("{mark}", {b}, "b", 1) + add("{note}", {n}, "n", 2)))
    """


def stop(path):
    return f'local m = _G.morse_meeting_keys if m and m.path == "{path}" then m.stop() end'


def hyprctl(*args):
    try:
        return subprocess.check_output(["hyprctl", *args], stdin=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL, timeout=1, text=True, errors="replace")
    except (OSError, subprocess.SubprocessError):
        return ""


def listen(stream, shortcuts):
    # A regular file keeps burst order without running a shell per key or
    # risking a blocking write to a pipe from the compositor's main thread.
    last = None
    while True:
        if last is None or time.monotonic() - last > 2.5:
            # A theme reload replaces the Lua state, its bindings and its timer.
            occupied = counts(hyprctl("binds"), shortcuts)
            if occupied is not None:
                hyprctl("eval", install(stream.name, shortcuts, occupied))
            else:
                print("bound 0", flush=True)
                return
            last = None
        for byte in stream.read():
            last = time.monotonic()
            event = chr(byte)
            if event in "0123":
                print(f"bound {event}", flush=True)
            elif event in "bn":
                print("highlight" if event == "b" else "quick", flush=True)
        if last is None:
            print("bound 0", flush=True)
            return
        if select.select([sys.stdin], [], [], 0.025)[0]:
            return


def main():
    shortcuts = letters(os.environ)
    if not any(shortcuts) or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        print("bound 0", flush=True)
        return
    signal.signal(signal.SIGTERM, lambda *_: sys.exit())
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="morse-keys-") as folder:
        with open(f"{folder}/events", "xb+", buffering=0) as stream:
            try:
                listen(stream, shortcuts)
            finally:
                hyprctl("eval", stop(stream.name))


if __name__ == "__main__":
    main()
