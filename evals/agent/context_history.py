"""Local, aggregate-only follow-up evidence for ambiguous Claude tool errors."""
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
from difflib import SequenceMatcher
import json
from pathlib import Path
import re

from claude_history import classify, residual, timestamp

CUTOFF = timestamp("2026-12-27T16:20Z")


@dataclass
class Call:
    order: int
    tool: str
    command: str
    result_order: int = 0
    failed: bool = False
    ambiguous: bool = False
    status: str = ""
    marker: str = ""


def sessions(path, before):
    streams = defaultdict(dict)
    with path.open("rb") as f:
        for order, line in enumerate(f, 1):
            if b'"tool_use"' not in line and b'"tool_result"' not in line:
                continue
            try:
                event = json.loads(line)
                if before and event.get("timestamp") and timestamp(event["timestamp"]) >= before:
                    continue
            except (ValueError, AttributeError):
                continue
            content = (event.get("message") or {}).get("content")
            if not isinstance(content, list):
                continue
            calls = streams[event.get("sessionId") or path.stem]
            for block in content:
                if not isinstance(block, dict):
                    continue
                if block.get("type") == "tool_use":
                    command = (block.get("input") or {}).get("command", "")
                    calls.setdefault(block["id"], Call(order, block["name"], command))
                elif block.get("type") == "tool_result":
                    call = calls.get(block.get("tool_use_id"))
                    if not call or call.result_order:
                        continue
                    call.result_order = order
                    call.failed = bool(block.get("is_error"))
                    if call.failed:
                        text = str(block.get("content"))
                        args = (call.tool, call.command, text)
                        call.ambiguous = classify(*args) == "other" and residual(*args)[0] == "ambiguous"
                        call.marker = marker(text)
                        match = re.match(r"Exit code (\d+)\b", text)
                        call.status = match[1] if match else ""
    return streams.values()


def cases(root, before):
    # Never join context across files. Prefer the longest context for duplicated calls.
    unique = {}
    for project in sorted(root.glob("*morse*")):
        if "-scratchpad-" in project.name:
            continue
        for path in sorted(project.rglob("*.jsonl")):
            for calls in sessions(path, before):
                for key, call in calls.items():
                    if not call.ambiguous:
                        continue
                    following = [x for x in calls.values() if x.order > call.result_order][:4]
                    if key not in unique or len(following) > len(unique[key][1]):
                        unique[key] = (call, following)
    return unique.values()


def marker(text):
    # Markers can appear in commands that inspect saved output, too.
    for name, pattern in (
        ("test_pass_line", r"Test run with .*passed after"),
        ("swift_diagnostic", r"\.swift:\d+:\d+: error:"),
        ("error_line", r"(?m)^error: "),
        ("signal_status", r"^Exit code (?:133|137)\b"),
    ):
        if re.search(pattern, text):
            return name
    return "no_specific_marker"


def relation(a, b):
    if a.tool != "Bash" or a.tool != b.tool or not a.command or not b.command:
        return None
    if a.command == b.command:
        return "identical"
    # Conservative screen for edited commands. A shared prefix alone is not proof.
    if min(len(a.command), len(b.command)) >= 40:
        if SequenceMatcher(None, a.command, b.command).ratio() >= 0.75:
            return "similar"
    pattern = r"(?<![\w.])[\w.-]{3,}\.(?:swift|json|py|sh|txt|md|yml|log|png|plist|zsh|rb|toml|html|ts|js|csv)\b"
    if set(re.findall(pattern, a.command)).intersection(re.findall(pattern, b.command)):
        return "shared_basename"
    return None


def summarize(root, before=CUTOFF):
    rows = list(cases(root, before))
    followup, markers, features = Counter(), Counter(), Counter()
    for call, following in rows:
        markers[call.marker] += 1
        if call.tool == "Bash":
            for feature, pattern in (
                ("semicolon", ";"), ("and_operator", "&&"), ("stderr_discard", r"2>\s*/dev/null"),
                ("final_ls_with_stderr_discard", r"(?:;|&&|\n)\s*ls\s+[^;|&\n]*2>\s*/dev/null\s*$"),
            ):
                if re.search(pattern, call.command):
                    features[feature] += 1
        matches = [(relation(call, x), x) for x in following]
        for label in ("identical", "similar", "shared_basename"):
            related = [x for kind, x in matches if kind == label]
            if related:
                first = related[0]
                outcome = "missing" if not first.result_order else "error" if first.failed else "non_error"
                followup[label + "_" + outcome] += 1
                break
        else:
            followup["unrelated" if following else "no_later_call"] += 1
    return {"events": len(rows), "markers": markers, "command_features_overlapping": features,
            "strongest_relation_next_four": followup}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home()/".claude/projects")
    parser.add_argument("--before", type=timestamp, default=CUTOFF)
    args = parser.parse_args()
    if not args.root.is_dir():
        parser.error("Claude project directory unavailable")
    print(json.dumps(summarize(args.root, args.before), indent=2))
