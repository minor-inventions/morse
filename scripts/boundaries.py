#!/usr/bin/env python3
"""MorseKit's layers hold: part of `just check` (its static stage).

Packages/MorseKit/Package.swift puts every target in one layer: shared services, a
feature, the shell or tools. This checks each target's dependencies in the manifest and
each `import` in its sources against those layers:

- a shared service uses only other shared services: it knows nothing about any feature;
- a feature uses shared services and its own targets: never another feature or the shell;
- the shell and tools may use anything.

A feature-to-feature edge can be allowed for now in the manifest's `grandfathered` list,
as "From -> To". An entry whose edge is gone fails too, so the list only shrinks. Every
target must be in exactly one layer, and every listed name must be a target.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = ROOT / "Packages/MorseKit"


def uncommented(swift: str) -> str:
    """`swift` without its `//` comments; a `//` inside a string (a URL) stays."""
    out, quoted, index = [], False, 0
    while index < len(swift):
        char = swift[index]
        if char == '"' and (index == 0 or swift[index - 1] != "\\"):
            quoted = not quoted
        elif not quoted and swift.startswith("//", index):
            index = swift.find("\n", index)
            if index < 0:
                break
            continue
        out.append(char)
        index += 1
    return "".join(out)


def closing(text: str, start: int) -> int:
    """The index of the bracket that closes the one at `start`."""
    pairs = {"[": "]", "(": ")"}
    depth, quoted = 0, False
    for index in range(start, len(text)):
        char = text[index]
        if char == '"':
            quoted = not quoted
        elif not quoted and char == text[start]:
            depth += 1
        elif not quoted and char == pairs[text[start]]:
            depth -= 1
            if depth == 0:
                return index
    sys.exit("boundaries: Package.swift has a bracket that never closes")


def literal(manifest: str, name: str) -> str:
    """The bracketed literal after `let <name>`."""
    match = re.search(rf"^let {name}(?:\s*:[^=]+)?\s*=\s*\[", manifest, re.M)
    if not match:
        sys.exit(f"boundaries: Package.swift has no `let {name} = [...]` layer list")
    start = match.end() - 1
    return manifest[start + 1 : closing(manifest, start)]


def targets(manifest: str) -> dict[str, dict]:
    """Each target: its source folder and the names in its `dependencies:` list (None when
    the list isn't a literal). Read as text: SwiftPM would resolve, fetch and rewrite
    Package.resolved just to show them."""
    found = {}
    for match in re.finditer(r"\.(target|executableTarget|testTarget)\(", manifest):
        call = manifest[match.end() - 1 : closing(manifest, match.end() - 1) + 1]
        name = re.match(r'\(\s*name:\s*"([^"]+)"', call)
        if not name:  # `.target(name: $0)` in a dependency list, not a target
            continue
        name = name.group(1)
        path = re.search(r'path:\s*"([^"]+)"', call)
        default = "Tests" if match.group(1) == "testTarget" else "Sources"
        dependencies = []
        listed = re.search(r"dependencies:\s*(\[)?", call)
        if listed and listed.group(1):
            start = listed.start(1)
            dependencies = names(call[start : closing(call, start) + 1])
        elif listed:
            dependencies = None
        found[name] = {"folder": path.group(1) if path else f"{default}/{name}", "dependencies": dependencies}
    return found


def names(text: str) -> list[str]:
    return re.findall(r'"([^"]+)"', text)


def layers(manifest: str) -> tuple[dict[str, str], set[tuple[str, str]]]:
    """Target → layer ("service", "feature:<name>", "shell" or "tool"), and the grandfathered edges."""
    layer: dict[str, str] = {}
    problems = []

    def put(target: str, where: str) -> None:
        if target in layer:
            problems.append(f"{target} is in two layers: {layer[target]} and {where}")
        layer[target] = where

    for target in names(literal(manifest, "services")):
        put(target, "service")
    for feature, members in re.findall(r'"([^"]+)"\s*:\s*\[([^\]]*)\]', literal(manifest, "features")):
        for target in names(members):
            put(target, f"feature:{feature}")
    for target in names(literal(manifest, "shell")):
        put(target, "shell")
    for target in names(literal(manifest, "tools")):
        put(target, "tool")
    allowed = set()
    for entry in names(literal(manifest, "grandfathered")):
        parts = [part.strip() for part in entry.split("->")]
        if len(parts) != 2 or not all(parts):
            problems.append(f'grandfathered entry "{entry}" isn\'t "From -> To"')
            continue
        allowed.add((parts[0], parts[1]))
    if problems:
        sys.exit("boundaries: " + "\n  ".join(["Package.swift's layers don't add up:", *problems]))
    return layer, allowed


IMPORT = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+"
    r"(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(\w+)"
)


def imports(folder: Path) -> list[tuple[str, Path, int]]:
    found = []
    for source in sorted(folder.rglob("*.swift")):
        for number, line in enumerate(source.read_text().splitlines(), 1):
            match = IMPORT.match(line)
            if match:
                found.append((match.group(1), source, number))
    return found


def allowed(source: str, target: str, layer: dict[str, str]) -> bool:
    mine, theirs = layer[source], layer[target]
    if mine in ("shell", "tool"):
        return True
    if mine == "service":
        return theirs == "service"
    return theirs == "service" or theirs == mine  # a feature


def why(source: str, target: str, layer: dict[str, str]) -> str:
    if layer[source] == "service":
        return "a shared service knows nothing about any feature, the shell or tools"
    return "a feature never depends on another feature, the shell or tools"


def check(package: Path) -> list[str]:
    manifest = uncommented((package / "Package.swift").read_text())
    layer, grandfathered = layers(manifest)
    declared = targets(manifest)
    failures = []
    for name in sorted(set(declared) - set(layer)):
        failures.append(f"{name} is in no layer: add it to one of the lists at the top of Package.swift")
    for name in sorted(set(layer) - set(declared)):
        failures.append(f"{name} is in a layer but isn't a target: take it out of Package.swift's lists")
    if failures:
        return failures

    edges: dict[tuple[str, str], str] = {}  # (from, to) → where it was found
    for name, target in declared.items():
        if target["dependencies"] is None:
            if layer[name] != "tool":
                failures.append(f"{name}'s dependencies aren't a plain list in Package.swift, so they can't be checked")
            continue
        for dependency in target["dependencies"]:
            if dependency in declared:
                edges.setdefault((name, dependency), "Package.swift")
        for module, source, number in imports(package / target["folder"]):
            if module in declared and module != name:
                edges.setdefault((name, module), f"{source.relative_to(ROOT)}:{number}")

    for (source, target), where in sorted(edges.items()):
        if allowed(source, target, layer) or (source, target) in grandfathered:
            continue
        failures.append(
            f"{source} ({layer[source]}) depends on {target} ({layer[target]}), in {where}: {why(source, target, layer)}."
        )
    for source, target in sorted(grandfathered):
        if (source, target) not in edges:
            failures.append(f'"{source} -> {target}" is grandfathered but gone: take it out of Package.swift')
        elif allowed(source, target, layer):
            failures.append(f'"{source} -> {target}" is grandfathered but allowed anyway: take it out')
    return failures


def main() -> None:
    failures = check(PACKAGE)
    if failures:
        print("boundaries: MorseKit's layers are broken (see the top of Packages/MorseKit/Package.swift):")
        for failure in failures:
            print(f"  {failure}")
        print("  Share through a shared service, or let the shell (MorseShell, the app) connect features.")
        sys.exit(1)


if __name__ == "__main__":
    main()
