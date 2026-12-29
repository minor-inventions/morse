#!/usr/bin/env python3
"""MorseKit's layers hold: part of `just check` (its static stage).

Packages/MorseKit/Package.swift puts every target in one layer: shared services, a
feature, the shell or tools. This checks each target's dependencies in the manifest and
each `import` in its sources against those layers:

- MorseText uses only Foundation, the standard library and the Blood core (MorseTextCore).
- a shared service uses only other shared services: it knows nothing about any feature;
- a feature uses shared services and its own targets: never another feature or the shell;
- the shell and tools may use anything.

A feature-to-feature edge can be allowed for now in the manifest's `grandfathered` list,
as "From -> To". An entry whose edge is gone fails too, so the list only shrinks. Every
target must be in exactly one layer and every listed name must be a target.

Swift reads the Swift: `swift package dump-package` gives the targets as SwiftPM sees them
(it reads the manifest only: no resolving, no network, Package.resolved untouched), and
`swiftc -emit-imported-modules` gives each target's imports, so comments, strings and
`;` can't hide or fake one. Imports are read as SwiftPM builds them, debug and release
(SWIFT_PACKAGE, with and without DEBUG); one only under `#if canImport(…)` or another
condition isn't seen.
scripts/test-boundaries.py tests this check.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = ROOT / "Packages/MorseKit"


class Broken(Exception):
    """Package.swift or a tool says something this check can't vouch for."""


def swift(*args: str, cwd: Path) -> str:
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        raise Broken(f"`{' '.join(args[:3])} …` failed:\n{result.stderr.strip()[-2000:]}")
    return result.stdout


def uncommented(swift: str) -> str:
    """`swift` with its comments blanked out, strings kept (lines stay where they were)."""
    out, index, depth = [], 0, 0
    while index < len(swift):
        if depth:  # in a /* */ comment, which nests
            if swift.startswith("*/", index):
                depth, index = depth - 1, index + 2
            elif swift.startswith("/*", index):
                depth, index = depth + 1, index + 2
            else:
                out.append("\n" if swift[index] == "\n" else " ")
                index += 1
        elif swift.startswith("/*", index):
            depth, index = 1, index + 2
            out.append("  ")
        elif swift.startswith("//", index):
            end = swift.find("\n", index)
            index = len(swift) if end < 0 else end
        elif swift[index] == '"':
            end = string_end(swift, index)
            out.append(swift[index:end])
            index = end
        else:
            out.append(swift[index])
            index += 1
    return "".join(out)


def string_end(swift: str, start: int) -> int:
    """Where the string literal opening at `start` ends (just past its closing quote)."""
    quote = '"""' if swift.startswith('"""', start) else '"'
    index = start + len(quote)
    while index < len(swift):
        if swift[index] == "\\":
            index += 2
        elif swift.startswith(quote, index):
            return index + len(quote)
        elif quote == '"' and swift[index] == "\n":
            break
        else:
            index += 1
    raise Broken("Package.swift has a string that never closes")


def block(manifest: str, name: str) -> str:
    """What's inside the brackets of `let <name> = [...]`, in `manifest` without comments."""
    match = re.search(rf"^let {name}\b[^=\n]*=\s*\[", manifest, re.M)
    if not match:
        raise Broken(f"Package.swift has no `let {name} = [...]` layer list")
    depth, start, index = 0, match.end() - 1, match.end() - 1
    while index < len(manifest):
        if manifest[index] == '"':
            index = string_end(manifest, index)
            continue
        depth += {"[": 1, "]": -1}.get(manifest[index], 0)
        index += 1
        if depth == 0:
            # Only a new declaration (or the end) may follow: not `+ [...]`, `.map`, `[0]`...
            rest = manifest[index:].lstrip()
            if manifest[index:].split("\n", 1)[0].strip() or (rest and not re.match(r"[\w@#]", rest)):
                raise Broken(f"`let {name}` in Package.swift holds more than plain strings")
            return manifest[start + 1 : index - 1]
    raise Broken(f"`let {name}` in Package.swift never closes")


def strings(text: str, name: str) -> list[str]:
    """The strings in a layer list that holds nothing else."""
    if re.sub(r'"[^"]*"|[\s,]', "", text):
        raise Broken(f"`let {name}` in Package.swift holds more than plain strings")
    return re.findall(r'"([^"]+)"', text)


def layers(manifest: str) -> tuple[dict[str, str], set[tuple[str, str]]]:
    """Target → layer ("service", "feature:<name>", "shell" or "tool"), and the grandfathered edges."""
    layer: dict[str, str] = {}
    problems = []

    def put(target: str, where: str) -> None:
        if target in layer:
            problems.append(f"{target} is in two layers: {layer[target]} and {where}")
        layer[target] = where

    manifest = uncommented(manifest)
    for target in strings(block(manifest, "services"), "services"):
        put(target, "service")
    features = block(manifest, "features")
    for feature, members in re.findall(r'"([^"]+)"\s*:\s*\[([^\]]*)\]', features):
        for target in strings(members, "features"):
            put(target, f"feature:{feature}")
    strings(re.sub(r'"[^"]*"\s*:\s*\[[^\]]*\]', "", features), "features")
    for target in strings(block(manifest, "shell"), "shell"):
        put(target, "shell")
    for target in strings(block(manifest, "tools"), "tools"):
        put(target, "tool")
    allowed = set()
    for entry in strings(block(manifest, "grandfathered"), "grandfathered"):
        parts = [part.strip() for part in entry.split("->")]
        kinds = [layer.get(part, "") for part in parts]
        if len(parts) != 2 or not all(kind.startswith("feature:") for kind in kinds) or kinds[0] == kinds[1]:
            problems.append(f'"{entry}" can\'t be grandfathered: only "From -> To", one feature using another')
            continue
        allowed.add((parts[0], parts[1]))
    if problems:
        raise Broken("Package.swift's layers don't add up:\n    " + "\n    ".join(problems))
    return layer, allowed


def imported(files: list[Path], cwd: Path) -> set[str]:
    """What `files` import in a debug build and in a release build."""
    if not files:
        return set()
    found = set()
    for flags in (["-D", "SWIFT_PACKAGE", "-D", "DEBUG"], ["-D", "SWIFT_PACKAGE"]):
        found |= set(
            swift(
                "swiftc", "-frontend", "-emit-imported-modules", "-swift-version", "6", *flags, *map(str, files),
                "-o", "/dev/stdout", cwd=cwd,
            ).split()
        )
    return found


def shown(path: Path, package: Path) -> str:
    return os.path.relpath(path, ROOT if path.is_relative_to(ROOT) else package)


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


def check(package: Path) -> list[str]:
    try:
        layer, grandfathered = layers((package / "Package.swift").read_text())
        declared = {target["name"]: target for target in json.loads(swift("swift", "package", "dump-package", cwd=package))["targets"]}
    except Broken as error:
        return [str(error)]
    failures = [f"{name} is in no layer: add it to one of the lists at the top of Package.swift" for name in sorted(set(declared) - set(layer))]
    failures += [f"{name} is in a layer but isn't a target: take it out of Package.swift's lists" for name in sorted(set(layer) - set(declared))]
    if failures:
        return failures

    edges: dict[tuple[str, str], str] = {}  # (from, to) → where it was found
    for name, target in declared.items():
        for dependency in target["dependencies"]:
            kind = next(iter(dependency))
            if kind in ("byName", "target") and dependency[kind][0] in declared:
                edges.setdefault((name, dependency[kind][0]), "Package.swift")
        if layer[name] in ("shell", "tool") or target["type"] == "binary":  # may use anything; no Swift to read
            continue
        folder = package / (target.get("path") or f"{'Tests' if target['type'] == 'test' else 'Sources'}/{name}")
        sources = sorted(folder.rglob("*.swift"))
        if not sources:
            failures.append(f"{name}: no Swift files in {shown(folder, package)}, so its imports can't be checked")
            continue
        try:
            imports = imported(sources, package)
            if name == "MorseText":
                if any(next(iter(d.values()))[0] != "MorseTextCore" for d in target["dependencies"]):
                    failures.append("MorseText must build without package or target dependencies besides MorseTextCore.")
                for module in sorted(imports - {"Swift", "Foundation", "MorseTextCore"}):
                    failures.append(f"MorseText imports {module}. Keep transcript processing independent of runtimes and the desktop.")
            for module in sorted(imports & set(declared) - {name}):
                if (name, module) in edges:
                    continue
                where = folder
                if not allowed(name, module, layer) and (name, module) not in grandfathered:
                    where = next((source for source in sources if module in imported([source], package)), folder)
                edges[(name, module)] = shown(where, package)
        except Broken as error:
            failures.append(f"{name}: {error}")

    for (source, target), where in sorted(edges.items()):
        if allowed(source, target, layer) or (source, target) in grandfathered:
            continue
        failures.append(f"{source} ({layer[source]}) depends on {target} ({layer[target]}), in {where}: {why(source, layer)}.")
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
