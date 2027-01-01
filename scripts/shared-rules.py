#!/usr/bin/env python3
"""New features are decided in Core, in Blood, so the Mac and Omarchy can't drift (ADR 0098).

Swift written before this rule is listed in Core/swift.txt and moves one feature at a time. Any other
Swift file in MorseKit fails here unless it's listed with the reason it can only be on the Mac:

    Packages/MorseKit/Sources/MorseAudio/Tap.swift: Core Audio's tap, a macOS device

A listed file that's gone fails too, and so does adding to the old files, so that list only shrinks. It
covers MorseKit's sources: App/ holds no logic, which other checks and reviewers look after. It can't see a
decision added to a file that's already listed: reviewers look for those.

Core's C exports need call sites in Mac library targets. Omarchy/build.sh test runs "bindings"
in the compiled workspace, including on portable CI. Each Core feature namespace needs at least
one common function reachable from Omarchy's main and from a C export used by Mac app code.
Each Machine.handle must also be shared. UI and behavior still need their own tests.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

import boundaries

ROOT = Path(__file__).resolve().parent.parent


OLD = "# Written before the rule"


def old(listing: str) -> set[str]:
    return {line for line in listing.partition(OLD)[2].splitlines() if line.strip()}


def problems(listing: str, files: set[str], before: str = "") -> list[str]:
    out, listed, waiting = [], set(), False
    for line in listing.splitlines():
        if line.startswith("# "):
            waiting = line == OLD
        elif line.strip():
            path, _, reason = line.partition(": ")
            listed.add(path)
            if not waiting and not reason.strip():
                out.append(f"{path}: say why only the Mac can have it, after a colon")
            if path not in files:
                out.append(f"{path}: gone, so remove it from Core/swift.txt")
    if before:
        for path in sorted(old(listing) - old(before)):
            out.append(f"{path}: wasn't written before the rule, so it can't be listed there")
    for path in sorted(files - listed):
        out.append(f"{path}: new Swift. Decide in Core/src and keep this to calling it, then list it in Core/swift.txt "
                   "with the reason this part has to be on the Mac")
    return out


def swift_calls(swift: str) -> set[str]:
    code = re.sub(r'"""[\s\S]*?"""|"(?:\\.|[^"\\])*"', ' ', boundaries.uncommented(swift))
    return set(re.findall(r'\b(morse_text_\w+)\s*\(', code))


def mac_calls() -> set[str]:
    package = ROOT / "Packages/MorseKit"
    targets, _ = boundaries.layers((package / "Package.swift").read_text())
    calls = set()
    for target, layer in targets.items():
        if layer == "tool":
            continue
        for path in (package / "Sources" / target).rglob("*.swift"):
            swift = path.read_text()
            if "morse_text_" in swift:
                calls.update(swift_calls(swift))
    return calls


def exports(blood: str) -> dict[str, str]:
    """Mac C symbol -> qualified function for Blood's caller graph."""
    pairs = re.findall(r'^\s*@export\("(morse_text_\w+)"\)\s+pub fn (\w+)\s*\(', blood, re.M)
    return {symbol: "morse.cabi." + fn for symbol, fn in pairs}


def core_exports(folder: Path) -> dict[str, str]:
    exported = {}
    for path in folder.rglob("*.blood"):
        if not path.name.endswith("_tests.blood"):
            exported.update(exports(path.read_text()))
    return exported


def missing_bindings(functions: set[str], mac: set[str], omarchy: set[str]) -> list[str]:
    def check(label: str, entries: set[str]) -> None:
        if entries & mac & omarchy:
            return
        missing = [name for name, bound in (("Mac", mac), ("Omarchy", omarchy)) if not entries & bound]
        if missing:
            errors.append(f"{label}: missing {' and '.join(missing)} binding")
        else:
            errors.append(f"{label}: Mac and Omarchy use different functions, share the decision in Core")

    errors = []
    # A shared helper in an existing namespace mustn't mask a missing state machine.
    # For Highlights keep checking capture and transcript alignment even if either disappears.
    required = {"morse.highlight.Machine.handle", "morse.highlight.target"}
    required.update(symbol for symbol in functions if symbol.endswith(".Machine.handle"))
    required.update(symbol for symbol in mac if symbol.startswith("morse.highlight."))
    for symbol in sorted(required):
        check(symbol, {symbol} & functions)
    namespaces = {}
    for symbol in functions:
        # Blood methods are named <namespace>.<Type>.<method>.
        prefix = symbol.rsplit(".", 1)[0]
        if prefix.rsplit(".", 1)[-1][:1].isupper():
            prefix = prefix.rsplit(".", 1)[0]
        namespaces.setdefault(prefix, set()).add(symbol)
    for namespace, entries in sorted(namespaces.items()):
        if not entries & required:
            check(namespace, entries)
    return errors


def bindings(blood: str, calls: set[str]) -> list[str]:
    """Use Blood's transitive callers. A name in a test or an unused adapter won't reach main."""
    def query(*args: str):
        return json.loads(subprocess.check_output([blood, "--json", *args]))

    functions = {
        item["name"] for item in query("map", "morse/src", "--kind", "fn", "--all")
        if item["sig"].startswith("pub fn ") and not item["name"].startswith("morse.cabi.")
        and not item["file"].endswith("_tests.blood")
    }
    bridges = {fn for symbol, fn in core_exports(Path("morse/src")).items() if symbol in calls}
    graph = query("show", "--callers", "--all", "--kind", "calls", *sorted(functions))
    if not graph["ok"] or {row["target"] for row in graph["items"]} != functions:
        return ["Blood did not report the callers of every Core function"]
    mac, omarchy = set(), set()
    for row in graph["items"]:
        callers = {entry["name"] for entry in row["callers"] if entry["kind"] == "fn"}
        if callers & bridges:
            mac.add(row["target"])
        if "morse_omarchy.main" in callers:
            omarchy.add(row["target"])
    return missing_bindings(functions, mac, omarchy)


def main() -> int:
    if sys.argv[1:] == ["test"]:
        assert swift_calls('''// morse_text_unused()
            /* nested /* morse_text_in_comment() */ */
            let hint = "morse_text_in_string()"
            let answer = morse_text_call(1, 2, 3)
            ''') == {"morse_text_call"}
        assert exports('''// @export("morse_text_old")
            @export("morse_text_call")
            pub fn c_call() -> u64 { 0 }
            ''') == {"morse_text_call": "morse.cabi.c_call"}
        common = {"morse.call.Call.look", "morse.highlight.Machine.handle", "morse.highlight.target"}
        assert not missing_bindings(common, common, common)
        for name in ("morse.highlight.Machine.handle", "morse.highlight.target"):
            assert missing_bindings(common, common, common - {name}) == [f"{name}: missing Omarchy binding"]
            assert missing_bindings(common, common - {name}, common) == [f"{name}: missing Mac binding"]
        assert missing_bindings(common | {"morse.highlight.guidance"}, common | {"morse.highlight.guidance"}, common) == [
            "morse.highlight.guidance: missing Omarchy binding"]
        new = common | {"morse.timer.start", "morse.timer.end"}
        assert missing_bindings(new, new, common) == ["morse.timer: missing Omarchy binding"]
        assert missing_bindings(new, common, new) == ["morse.timer: missing Mac binding"]
        assert missing_bindings(new, new - {"morse.timer.start"}, new - {"morse.timer.end"})
        assert not missing_bindings(new, new - {"morse.timer.start"}, new)
        machine = new | {"morse.timer.Machine.handle"}
        assert missing_bindings(machine, machine, new) == ["morse.timer.Machine.handle: missing Omarchy binding"]
        listing = "# Only on the Mac\na.swift: a device\nb.swift\n# Written before the rule\nc.swift\ngone.swift\n"
        found = problems(listing, {"a.swift", "b.swift", "c.swift", "new.swift"})
        assert [line.split(":")[0] for line in found] == ["b.swift", "gone.swift", "new.swift"], found
        assert problems(listing.replace("gone.swift\n", "").replace("b.swift\n", ""), {"a.swift", "c.swift"}) == []
        assert problems(listing, {"a.swift", "c.swift"}, listing.replace("c.swift\n", ""))[-1].startswith("c.swift: wasn't")
        return 0
    if sys.argv[1:] and not (len(sys.argv) == 3 and sys.argv[1] == "bindings"):
        sys.exit("usage: shared-rules.py [test | bindings BLOOD]")
    if sys.argv[1:]:
        found = bindings(sys.argv[2], mac_calls())
        for line in found:
            print(line)
        return 1 if found else 0
    sources = ROOT / "Packages/MorseKit/Sources"
    files = {str(path.relative_to(ROOT)) for path in sources.rglob("*.swift")}
    def git(*args: str) -> str:
        """Nothing without the main branch here."""
        return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=False).stdout

    # The change that adds the list compares with the Swift already on main.
    before = git("show", "origin/main:Core/swift.txt") or OLD + "\n" + git("ls-tree", "-r", "--name-only", "origin/main", "Packages/MorseKit/Sources")
    found = problems((ROOT / "Core/swift.txt").read_text(), files, before if before.strip() != OLD else "")
    for symbol in sorted(core_exports(ROOT / "Core/src").keys() - mac_calls()):
        found.append(f"{symbol}: exported by Core but unused by the Mac app")
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
