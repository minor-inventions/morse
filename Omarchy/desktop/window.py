"""One AT-SPI read for dictation. Only the parent process gets the result."""

import os
import signal
import sys


def children(node, limit):
    for index in range(min(node.get_child_count(), limit)):
        child = node.get_child_at_index(index)
        if child is not None:
            yield child


def capture(desktop, pid, api):
    state = api.StateType
    app = next((a for a in children(desktop, 256) if a.get_process_id() == pid), None)
    if app is None:
        return ""
    active = [w for w in children(app, 64) if w.get_state_set().contains(state.ACTIVE)]
    if len(active) != 1:
        return ""

    labels = []
    field = ""
    remaining = 4095  # keep the final newline in the same atomic pipe write
    queue = [active[0]]
    for node in queue:
        flags = node.get_state_set()
        focused = flags.contains(state.FOCUSED)
        role = node.get_role()
        if role in (api.Role.PASSWORD_TEXT, api.Role.INVALID, api.Role.UNKNOWN):
            if focused:
                return ""
            continue
        if (
            flags.contains(state.DEFUNCT)
            or not flags.contains(state.VISIBLE)
            or not flags.contains(state.SHOWING)
        ):
            continue
        if flags.contains(state.EDITABLE):
            if focused and node.get_text_iface() is not None:
                caret = api.Text.get_caret_offset(node)
                if caret >= 0:
                    value = api.Text.get_text(node, max(0, caret - 512), caret)
                    if value:
                        field = value
            continue
        label = node.get_name()
        if label and len(label) <= 512 and remaining > 0:
            labels.append(label)
            remaining -= len(label.encode()) + 1
        queue.extend(children(node, 256 - len(queue)))

    if not active[0].get_state_set().contains(state.ACTIVE):
        return ""
    if field:
        labels.insert(0, field)
    while labels and len("\n".join(labels).encode()) > 4095:
        labels.pop()
    return "\n".join(labels)


def main():
    signal.setitimer(signal.ITIMER_REAL, 0.18)
    import gi

    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi, GLib

    Atspi.set_timeout(20, 30)
    try:
        desktop = Atspi.get_desktop(0)
        if desktop is None:
            return
        value = capture(desktop, int(sys.argv[1]), Atspi)
    except GLib.Error:
        # The window or an individual control can disappear mid-read.
        return
    if value:
        os.write(1, value.encode() + b"\n")


if __name__ == "__main__":
    try:
        main()
    except (ImportError, ValueError, OSError):
        # AT-SPI is optional.
        sys.exit(1)
