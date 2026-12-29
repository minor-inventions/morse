#!/usr/bin/env python3
"""Tests for scripts/boundaries.py, on small packages written to a temporary folder.
Part of `just check` (its static stage)."""

import importlib.util
import tempfile
import unittest
import unittest.mock
from pathlib import Path

spec = importlib.util.spec_from_file_location("boundaries", Path(__file__).with_name("boundaries.py"))
boundaries = importlib.util.module_from_spec(spec)
spec.loader.exec_module(boundaries)

LAYERS = """
/* Not a layer list: a comment.
let grandfathered = ["FeatA -> FeatB"]
*/
let services = [
    "MorseText",
    "Svc",  // a shared service [see "notes]"
]
let features = [
    "one": ["FeatA", "FeatA2"],
    "two": ["FeatB"],
]
let shell = ["Shell"]
let tools = ["Tool", "Tests"]
let grandfathered: [String] = [GRANDFATHERED]
"""

TARGETS = {
    "MorseText": '.target(name: "MorseText")',
    "Svc": '.target(name: "Svc")',
    "FeatA": '.target(name: "FeatA", dependencies: ["Svc", "FeatA2"])',
    "FeatA2": '.target(name: "FeatA2", dependencies: [.target(name: "Svc")])',
    "FeatB": '.target(name: "FeatB", dependencies: ["Svc"])',
    "Shell": '.target(name: "Shell", dependencies: ["FeatA", "FeatB"])',
    "Tool": '.executableTarget(name: "Tool", dependencies: [.target(name: "FeatB"), "FeatA"])',
    "Tests": '.testTarget(name: "Tests", dependencies: ["Svc", "Shell"].map { .target(name: $0) })',
}


class BoundariesTests(unittest.TestCase):
    def check(self, sources=None, targets=None, grandfathered="", drop=()):
        """Failures for a package with the targets above (less `drop`), `targets` replacing
        or adding some, and `sources` as {path: Swift text}."""
        with tempfile.TemporaryDirectory() as folder:
            package = Path(folder)
            declared = {name: text for name, text in {**TARGETS, **(targets or {})}.items() if name not in drop}
            manifest = (
                "// swift-tools-version: 6.0\nimport PackageDescription\n"
                + LAYERS.replace("GRANDFATHERED", grandfathered)
                + 'let package = Package(\n    name: "P",\n    targets: [\n        '
                + ",\n        ".join(declared.values())
                + ",\n    ]\n)\n"
            )
            (package / "Package.swift").write_text(manifest)
            for name in [*declared, "Extra"]:
                if "path:" not in declared.get(name, ""):
                    folder = package / ("Tests" if name == "Tests" else "Sources") / name
                    folder.mkdir(parents=True, exist_ok=True)
                    (folder / "x.swift").write_text("import Foundation\n")
            for path, text in (sources or {}).items():
                (package / path).parent.mkdir(parents=True, exist_ok=True)
                (package / path).write_text(text)
            return boundaries.check(package)

    def fails(self, failures, *parts):
        self.assertTrue(failures, "expected a failure")
        self.assertTrue(any(all(part in failure for part in parts) for failure in failures), failures)

    def test_clean_package_passes(self):
        self.assertEqual(self.check(), [])

    def test_morsekit_passes(self):
        self.assertEqual(boundaries.check(boundaries.PACKAGE), [])

    def test_text_processing_stays_independent_of_runtimes_and_desktop_frameworks(self):
        self.fails(self.check({"Sources/MorseText/x.swift": "import AppKit\n"}), "MorseText", "AppKit")
        target = '.target(name: "MorseText", dependencies: ["Svc"])'
        self.fails(self.check(targets={"MorseText": target}), "MorseText", "dependencies")

    def test_text_processing_may_use_its_blood_core(self):
        targets = {
            "MorseText": '.target(name: "MorseText", dependencies: ["MorseTextCore"])',
            "MorseTextCore": '.binaryTarget(name: "MorseTextCore", path: "MorseTextCore.xcframework")',
        }
        with unittest.mock.patch.dict(globals(), LAYERS=LAYERS.replace('"MorseText",', '"MorseText", "MorseTextCore",')):
            self.assertEqual(self.check(targets=targets), [])

    def test_feature_importing_another_feature_fails(self):
        self.fails(self.check({"Sources/FeatA/x.swift": "import FeatB\n"}), "FeatA (feature:one)", "FeatB", "Sources/FeatA/x.swift")

    def test_import_after_a_semicolon_or_comment_or_in_backticks_fails(self):
        for text in ["import Foundation; import FeatB\n", "/* note */ import FeatB\n", "import `FeatB`\n",
                     "@testable import FeatB\n", "#if DEBUG\nimport FeatB\n#endif\n",
                     "#if !DEBUG\nimport FeatB\n#endif\n", "#if SWIFT_PACKAGE\nimport FeatB\n#endif\n"]:
            with self.subTest(text=text):
                self.fails(self.check({"Sources/FeatA/x.swift": text}), "depends on FeatB")

    def test_import_inside_a_comment_or_string_passes(self):
        text = '/*\nimport FeatB\n /* nested */ */\nlet doc = """\nimport FeatB\n"""\nlet s = "\\("a") import FeatB"\n'
        self.assertEqual(self.check({"Sources/FeatA/x.swift": text}), [])

    def test_manifest_edge_to_another_feature_fails(self):
        targets = {"FeatA": '.target(name: "FeatA", dependencies: ["Svc", "FeatB"])'}
        self.fails(self.check(targets=targets), "FeatA (feature:one) depends on FeatB", "Package.swift")

    def test_dependency_named_in_another_target_hides_nothing(self):
        targets = {
            "Svc": '.target(name: "Svc", dependencies: ["FeatA"])',
            "Tool": '.executableTarget(name: "Tool", dependencies: [.target(name: "Svc")])',
        }
        self.fails(self.check(targets=targets), "Svc (service) depends on FeatA")

    def test_computed_dependencies_are_checked_as_swiftpm_reads_them(self):
        for value in ['["Svc"] + ["FeatB"]', '["Svc", .target(name: "FeatB")]', '["Svc", .byName(name: "FeatB")]']:
            with self.subTest(value=value):
                targets = {"FeatA": f'.target(name: "FeatA", dependencies: {value})'}
                self.fails(self.check(targets=targets), "FeatA (feature:one) depends on FeatB", "Package.swift")

    def test_commented_out_dependency_passes(self):
        targets = {"FeatA": '.target(name: "FeatA", dependencies: ["Svc", /* "FeatB" */ // "FeatB"\n])'}
        self.assertEqual(self.check(targets=targets), [])

    def test_service_using_a_feature_or_the_shell_fails(self):
        for module, layer in [("FeatA", "feature:one"), ("Shell", "shell")]:
            with self.subTest(module=module):
                failures = self.check({"Sources/Svc/x.swift": f"import {module}\n"})
                self.fails(failures, "Svc (service) depends on", f"({layer})")

    def test_feature_using_the_shell_fails(self):
        self.fails(self.check({"Sources/FeatB/x.swift": "import Shell\n"}), "FeatB (feature:two) depends on Shell")

    def test_grandfathered_feature_edge_passes_until_it_is_gone(self):
        source = {"Sources/FeatA/x.swift": "import FeatB\n"}
        self.assertEqual(self.check(source, grandfathered='"FeatA -> FeatB"'), [])
        self.fails(self.check(grandfathered='"FeatA -> FeatB"'), '"FeatA -> FeatB" is grandfathered but gone')

    def test_only_feature_to_feature_edges_can_be_grandfathered(self):
        for entry in ["Svc -> FeatA", "FeatB -> Shell", "FeatA -> FeatA2", "FeatA FeatB"]:
            with self.subTest(entry=entry):
                failures = self.check({"Sources/Svc/x.swift": "import FeatA\n"}, grandfathered=f'"{entry}"')
                self.fails(failures, f'"{entry}" can\'t be grandfathered')

    def test_layer_lists_hold_only_plain_strings(self):
        for value in ['"FeatA -> FeatB"] + more + [', '"FeatA -> FeatB"]\n    + ["FeatB -> FeatA"', '].map { $0 } + [']:
            with self.subTest(value=value):
                failures = self.check(grandfathered=value)
                self.fails(failures, "`let grandfathered` in Package.swift holds more than plain strings")

    def test_comments_in_layer_lists_change_nothing(self):
        # LAYERS also has brackets in a comment, and a commented-out list.
        commented = '\n  // ] [ "FeatA -> FeatB"\n] /* ] */ // [\nlet unused: [String] = ['
        failures = self.check({"Sources/FeatA/x.swift": "import FeatB\n"}, grandfathered=commented)
        self.fails(failures, "FeatA (feature:one) depends on FeatB")

    def test_every_target_in_exactly_one_layer(self):
        self.fails(self.check(targets={"Extra": '.target(name: "Extra", path: "Sources/Extra")'}), "Extra is in no layer")
        self.fails(self.check(drop=["Tool"]), "Tool is in a layer but isn't a target")
        self.assertEqual(self.check({"Sources/Svc/x.swift": ""}, targets={"Svc": '.target(name: "Svc", path: "Sources/Svc")'}), [])

    def test_a_manifest_swiftpm_rejects_fails(self):
        targets = {"Dup": '.target(name: "FeatB", dependencies: ["FeatA"])'}
        self.fails(self.check(targets=targets), "swift package dump-package")

    def test_a_custom_path_is_scanned(self):
        custom = {"Svc": '.target(name: "Svc", path: "Custom/Svc")'}
        self.fails(self.check({"Custom/Svc/x.swift": "import FeatA\n"}, targets=custom), "Svc (service) depends on FeatA", "Custom/Svc/x.swift")

    def test_a_target_without_swift_files_fails(self):
        for path, sources in [("Missing/Svc", {}), ("Empty/Svc", {"Empty/Svc/notes.txt": ""})]:
            with self.subTest(path=path):
                custom = {"Svc": f'.target(name: "Svc", path: "{path}")'}
                self.fails(self.check(sources, targets=custom), f"Svc: no Swift files in {path}")


if __name__ == "__main__":
    unittest.main(verbosity=0)
