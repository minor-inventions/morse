"""The reader never needs access to the developer's real desktop."""

import importlib.util
import unittest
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
    def capture(self, *nodes):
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

    def test_scope(self):
        text = self.capture(
            Node("label", "FluidAudio"),
            Node("password", None, Node("label", None)),
            Node("label", None, states=()),
            Node("entry", None, states=("editable", "showing", "visible")),
        )
        self.assertEqual(text, "OpenWhispr\nFluidAudio")

    def test_focused_password(self):
        self.assertEqual(self.capture(Node("password", None, states=("focused", "showing", "visible"))), "")

    def test_budget(self):
        text = self.capture(*[Node("label", "Ö" * 200) for _ in range(300)])
        self.assertLess(len(text.encode()), 4096)


if __name__ == "__main__":
    unittest.main()
