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
target must be in exactly one layer, every listed name must be a target, and a checked
target's dependencies must be a plain list. The manifest is read as text: SwiftPM would
resolve, fetch and rewrite Package.resolved just to show it. scripts/test-boundaries.py
tests this check.
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = ROOT / "Packages/MorseKit"
TARGET_KINDS = ("target", "executableTarget", "testTarget", "macro", "plugin", "binaryTarget", "systemLibrary")


class Unreadable(Exception):
    """Package.swift says something this check can't read, so it can't vouch for it."""


# Swift text: comments and string literals, so neither hides nor fakes an `import` or a name.


def _starts_string(text: str, index: int) -> bool:
    return text[index] == '"' or (text[index] == "#" and re.match(r'#+"', text[index:]) is not None)


def _string_end(text: str, start: int) -> int:
    """The index just past the string literal starting at `start` (a `"` or a raw `#"`)."""
    hashes = len(text[start:]) - len(text[start:].lstrip("#"))
    quote_at = start + hashes
    multiline = text.startswith('"""', quote_at)
    close = ('"""' if multiline else '"') + "#" * hashes
    index = quote_at + (3 if multiline else 1)
    while index < len(text):
        if text.startswith("\\" + "#" * hashes, index):
            after = index + 1 + hashes
            if after < len(text) and text[after] == "(":
                index = _interpolation_end(text, after)
                continue
            index = after + 1
            continue
        if text.startswith(close, index):
            return index + len(close)
        if text[index] == "\n" and not multiline:
            return index
        index += 1
    return len(text)


def _interpolation_end(text: str, open_paren: int) -> int:
    """The index just past the `)` that closes a string interpolation's `(`."""
    depth, index = 0, open_paren
    while index < len(text):
        if _starts_string(text, index):
            index = _string_end(text, index)
            continue
        depth += {"(": 1, ")": -1}.get(text[index], 0)
        index += 1
        if depth == 0:
            return index
    return len(text)


def scrub(text: str, keep_strings: bool) -> str:
    """`text` with comments blanked, and string literals too unless `keep_strings`. Line
    breaks stay, so line numbers still match."""
    out, index = [], 0
    while index < len(text):
        if text.startswith("//", index):
            end = text.find("\n", index)
            index = len(text) if end < 0 else end
            continue
        if text.startswith("/*", index):
            depth, end = 0, index
            while end < len(text):
                if text.startswith("/*", end):
                    depth, end = depth + 1, end + 2
                elif text.startswith("*/", end):
                    depth, end = depth - 1, end + 2
                    if depth == 0:
                        break
                else:
                    end += 1
            out.append(" " + "\n" * text.count("\n", index, end))
            index = end
            continue
        if _starts_string(text, index):
            end = _string_end(text, index)
            out.append(text[index:end] if keep_strings else '""' + "\n" * text.count("\n", index, end))
            index = end
            continue
        out.append(text[index])
        index += 1
    return "".join(out)


# Reading Package.swift (comments already gone, strings kept).

PAIRS = {"(": ")", "[": "]", "{": "}"}


def closing(text: str, start: int) -> int:
    """The index of the bracket that closes the one at `start`."""
    depth, index = 0, start
    while index < len(text):
        char = text[index]
        if _starts_string(text, index):
            index = _string_end(text, index)
            continue
        if char in PAIRS:
            depth += 1
        elif char in PAIRS.values():
            depth -= 1
            if depth == 0:
                return index
        index += 1
    raise Unreadable("a bracket that never closes")


def split_top(text: str) -> list[str]:
    """`text` split at its top-level commas: a list's items, or a call's arguments."""
    parts, depth, index, start = [], 0, 0, 0
    while index < len(text):
        char = text[index]
        if _starts_string(text, index):
            index = _string_end(text, index)
            continue
        if char in PAIRS:
            depth += 1
        elif char in PAIRS.values():
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(text[start:index])
            start = index + 1
        index += 1
    parts.append(text[start:])
    return [part.strip() for part in parts if part.strip()]


def bracketed(value: str, opener: str) -> str | None:
    """The inside of `value` when it's exactly one `opener`…closer literal, else None."""
    value = value.strip()
    if not value.startswith(opener) or closing(value, 0) != len(value) - 1:
        return None
    return value[1:-1]


def arguments(call: str) -> dict[str, str]:
    """A call's labelled arguments, from `(label: value, …)`."""
    inside = bracketed(call, "(")
    if inside is None:
        raise Unreadable(f"a call it can't read: {call[:60]}")
    found = {}
    for part in split_top(inside):
        label = re.match(r"(\w+)\s*:", part)
        if label:
            found[label.group(1)] = part[label.end() :].strip()
    return found


def literal(manifest: str, name: str) -> list[str]:
    """The items of the plain list after `let <name> =`."""
    match = re.search(rf"^let {name}(?:\s*:[^=\n]+)?\s*=\s*", manifest, re.M)
    if not match:
        raise Unreadable(f"no `let {name} = [...]` layer list")
    start = match.end()
    if manifest[start] != "[":
        raise Unreadable(f"`let {name}` isn't a plain list")
    return split_top(manifest[start + 1 : closing(manifest, start)])


def text_of(item: str, what: str) -> str:
    match = re.fullmatch(r'"([^"\\]+)"', item.strip())
    if not match:
        raise Unreadable(f"{what} has an entry that isn't a plain string: {item[:60]}")
    return match.group(1)


def layers(manifest: str) -> tuple[dict[str, str], set[tuple[str, str]]]:
    """Target → layer ("service", "feature:<name>", "shell" or "tool"), and the grandfathered edges."""
    layer: dict[str, str] = {}
    problems = []

    def put(target: str, where: str) -> None:
        if target in layer:
            problems.append(f"{target} is in two layers: {layer[target]} and {where}")
        layer[target] = where

    for item in literal(manifest, "services"):
        put(text_of(item, "services"), "service")
    for item in literal(manifest, "features"):
        match = re.fullmatch(r'"([^"\\]+)"\s*:\s*(\[.*\])', item, re.S)
        members = bracketed(match.group(2), "[") if match else None
        if members is None:
            raise Unreadable(f'features has an entry that isn\'t `"name": [targets]`: {item[:60]}')
        for member in split_top(members):
            put(text_of(member, "features"), f"feature:{match.group(1)}")
    for item in literal(manifest, "shell"):
        put(text_of(item, "shell"), "shell")
    for item in literal(manifest, "tools"):
        put(text_of(item, "tools"), "tool")
    allowed = set()
    for item in literal(manifest, "grandfathered"):
        entry = text_of(item, "grandfathered")
        parts = [part.strip() for part in entry.split("->")]
        if len(parts) != 2 or not all(parts):
            problems.append(f'grandfathered entry "{entry}" isn\'t "From -> To"')
            continue
        source, target = parts
        kinds = layer.get(source, ""), layer.get(target, "")
        if not all(kind.startswith("feature:") for kind in kinds) or kinds[0] == kinds[1]:
            problems.append(f'"{entry}" can\'t be grandfathered: only one feature using another can be')
            continue
        allowed.add((source, target))
    if problems:
        raise Unreadable("its layers don't add up:\n    " + "\n    ".join(problems))
    return layer, allowed


def dependency_names(value: str) -> list[str] | None:
    """The package's own targets named in a `dependencies:` value; None when it isn't a plain list."""
    inside = bracketed(value, "[")
    if inside is None:
        return None
    names = []
    for item in split_top(inside):
        if item.startswith('"'):
            names.append(text_of(item, "a dependencies list"))
        elif re.match(r"\.(target|byName)\s*\(", item):
            name = arguments(item[item.index("(") :]).get("name", "")
            names.append(text_of(name, "a dependency"))
        elif not re.match(r"\.product\s*\(", item):
            return None
    return names


def targets(manifest: str) -> dict[str, dict]:
    """Each target in `Package(… targets: […])`: its source folder, and the names in its
    `dependencies:` (None when they aren't a plain list)."""
    package = re.search(r"^let package\s*=\s*Package\s*\(", manifest, re.M)
    if not package:
        raise Unreadable("no `let package = Package(…)`")
    start = package.end() - 1
    listed = arguments(manifest[start : closing(manifest, start) + 1]).get("targets")
    items = bracketed(listed or "", "[")
    if items is None:
        raise Unreadable("`targets:` isn't a plain list")
    found: dict[str, dict] = {}
    for item in split_top(items):
        kind = re.match(rf"\.({'|'.join(TARGET_KINDS)})\s*(?=\()", item)
        if not kind:
            raise Unreadable(f"`targets:` has an entry that isn't a target: {item[:60]}")
        args = arguments(item[kind.end() :])
        name = text_of(args.get("name", ""), "a target's name")
        if name in found:
            raise Unreadable(f"{name} is declared twice")
        path = args.get("path")
        default = "Tests" if kind.group(1) == "testTarget" else "Sources"
        found[name] = {
            "folder": text_of(path, f"{name}'s path") if path else f"{default}/{name}",
            "dependencies": dependency_names(args["dependencies"]) if "dependencies" in args else [],
        }
    return found


# Imports in a target's sources (comments and strings already gone).

IMPORT = re.compile(
    r"\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+"
    r"(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?`?(\w+)`?"
)


def imports(folder: Path) -> list[tuple[str, Path, int]]:
    found = []
    for source in sorted(folder.rglob("*.swift")):
        code = scrub(source.read_text(), keep_strings=False)
        for number, line in enumerate(code.splitlines(), 1):
            for statement in line.split(";"):
                match = IMPORT.match(statement)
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


def why(source: str, layer: dict[str, str]) -> str:
    if layer[source] == "service":
        return "a shared service knows nothing about any feature, the shell or tools"
    return "a feature never depends on another feature, the shell or tools"


def shown(path: Path, package: Path) -> str:
    return os.path.relpath(path, ROOT if path.is_relative_to(ROOT) else package)


def check(package: Path) -> list[str]:
    try:
        manifest = scrub((package / "Package.swift").read_text(), keep_strings=True)
        layer, grandfathered = layers(manifest)
        declared = targets(manifest)
    except Unreadable as error:
        return [f"Package.swift: {error}"]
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
        folder = package / target["folder"]
        if not folder.is_dir():
            failures.append(f"{name}'s sources aren't at {shown(folder, package)}")
            continue
        for module, source, number in imports(folder):
            if module in declared and module != name:
                edges.setdefault((name, module), f"{shown(source, package)}:{number}")

    for (source, target), where in sorted(edges.items()):
        if allowed(source, target, layer) or (source, target) in grandfathered:
            continue
        failures.append(
            f"{source} ({layer[source]}) depends on {target} ({layer[target]}), in {where}: {why(source, layer)}."
        )
    for source, target in sorted(grandfathered - set(edges)):
        failures.append(f'"{source} -> {target}" is grandfathered but gone: take it out of Package.swift')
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
