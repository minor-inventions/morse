"""The reader never needs access to the developer's real desktop."""

import importlib.util
import unittest
from unittest.mock import Mock
from pathlib import Path
from types import SimpleNamespace

spec = importlib.util.spec_from_file_location(
    "reader", Path(__file__).resolve().parents[1] / "desktop/window.py"
)
reader = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reader)


class Node:
    def __init__(self, role, name="", *children, states=("showing", "visible"), pid=1):
        self.role, self.name, self.children, self.states, self.pid = role, name, children, states, pid

    def get_child_count(self):
        return len(self.children)

    def get_child_at_index(self, i):
        return self.children[i]

    def get_process_id(self):
        return self.pid

    def get_role(self):
        return self.role

    def get_state_set(self):
        return SimpleNamespace(contains=self.states.__contains__)

    def get_name(self):
        if self.name is None:
            raise AssertionError("read forbidden control")
        return self.name


class Window(unittest.TestCase):
    def capture(self, *nodes, text=None):
        desktop = Node(
            "desktop",
            "",
            Node("app", "", Node("frame", None, states=("active",)), pid=2),
            Node(
                "app",
                "",
                Node("frame", None),
                Node("frame", "OpenWhispr", *nodes, states=("active", "showing", "visible")),
            ),
        )
        return reader.capture(
            desktop,
            1,
            SimpleNamespace(
                Text=text,
                StateType=SimpleNamespace(
                    ACTIVE="active",
                    SHOWING="showing",
                    VISIBLE="visible",
                    FOCUSED="focused",
                    EDITABLE="editable",
                    DEFUNCT="defunct",
                ),
                Role=SimpleNamespace(PASSWORD_TEXT="password", INVALID="invalid", UNKNOWN="unknown"),
            ),
        )

    def test_missing_focus_never_releases_labels(self):
        fields = [Node("label", "OpenWhispr") for _ in range(256)]
        fields.append(Node("password", None, states=("showing", "visible", "focused")))
        self.assertEqual(self.capture(*fields), "")
        self.assertEqual(self.capture(Node("label", "OpenWhispr")), "")

    def test_scope(self):
        text = self.capture(
            Node("label", "FluidAudio", states=("showing", "visible", "focused")),
            Node("password", None, Node("label", None)),
            Node("label", None, states=()),
            Node("entry", None, states=("editable", "showing", "visible")),
        )
        self.assertEqual(text, "OpenWhispr\nFluidAudio")

    def test_focused_password(self):
        self.assertEqual(self.capture(Node("password", None, states=("focused", "showing", "visible"))), "")

    def test_only_the_focused_entry_supplies_text(self):
        field = Node("entry", None, states=("focused", "editable", "showing", "visible"))
        field.get_text_iface = lambda: field
        text = Mock()
        text.get_caret_offset.return_value = 556
        text.get_text.return_value = "Qwen3"
        self.assertEqual(self.capture(field, text=text), "Qwen3\nOpenWhispr")
        text.get_text.assert_called_once_with(field, 44, 556)

    def test_window_switch_discards_read(self):
        a, b = ("0x01", 42), ("0x02", 42)
        front = Mock(side_effect=[a, b])
        self.assertEqual(reader.snapshot(front, lambda pid: "Qwen3"), b"")

    def test_one_atomic_record(self):
        import json

        record = reader.snapshot(lambda: ("0x01", 42), lambda pid: 'Qwen3 "name"\n' + "Ö" * 2040)
        self.assertLessEqual(len(record), 4096)
        self.assertTrue(record.endswith(b"\n"))
        value = json.loads(record)
        self.assertEqual((value["address"], value["pid"]), ("0x01", 42))
        self.assertTrue(value["text"].startswith("Qwen3"))

    def test_budget(self):
        text = self.capture(
            Node("label", "Focus", states=("showing", "visible", "focused")),
            *[Node("label", "Ö" * 200) for _ in range(300)],
        )
        self.assertIn("Focus", text)
        self.assertLess(len(text.encode()), 4096)


if __name__ == "__main__":
    unittest.main()
