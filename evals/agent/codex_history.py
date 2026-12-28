"""Count known failure signatures in local Morse Codex tool results, never prompts.

Run with --before 2026-12-27T16:00 to exclude eval development. Counts refer to
distinct calls containing the signature, not necessarily distinct incidents.
"""

import argparse
import json
import re
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

SIGNATURES = {
    "zsh_unmatched_glob": re.compile(r"zsh:\d+: no matches found:"),
    "python_missing_pillow": re.compile(r"ModuleNotFoundError: No module named 'PIL'"),
    "missing_js_helper": re.compile(r"TypeError: eval\(\.\.\.\) is not a function"),
    "missing_path": re.compile(r"No such file or directory"),
}


def utc(value):
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def result_text(output):
    if isinstance(output, str):
        return output
    if isinstance(output, list):
        return "\n".join(
            item["text"]
            for item in output
            if isinstance(item, dict) and isinstance(item.get("text"), str)
        )
    return ""


def summarize(root, before):
    seen = set()
    totals = Counter()
    matches = Counter()
    sessions = Counter()
    for folder in ("sessions", "archived_sessions"):
        for path in sorted((root / folder).rglob("*.jsonl")):
            totals["files"] += 1
            hits = set()
            try:
                with path.open("rb") as stream:
                    meta = json.loads(next(stream))["payload"]
                    if "morse" not in Path(meta["cwd"]).parts:
                        continue
                    if before and utc(meta["timestamp"]) >= before:
                        continue
                    totals[folder] += 1
                    for line in stream:
                        if b"call_output" not in line:
                            continue
                        try:
                            event = json.loads(line)
                        except (ValueError, UnicodeError):
                            totals["malformed_results"] += 1
                            continue
                        item = event.get("payload", {})
                        if event.get("type") != "response_item" or item.get("type") not in (
                            "custom_tool_call_output",
                            "function_call_output",
                        ):
                            continue
                        if before and utc(event["timestamp"]) >= before:
                            continue
                        key = item.get("call_id")
                        if not key or key in seen:
                            continue
                        seen.add(key)
                        output = result_text(item.get("output"))
                        for name, pattern in SIGNATURES.items():
                            if pattern.search(output):
                                matches[name] += 1
                                hits.add(name)
            except (OSError, KeyError, TypeError, ValueError, StopIteration):
                totals["incomplete_files"] += 1
            sessions.update(hits)
    return {
        "coverage": dict(totals),
        "distinct_calls": len(seen),
        "signatures": {
            key: {"calls": matches[key], "sessions": sessions[key]} for key in SIGNATURES
        },
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / ".codex")
    parser.add_argument("--before", type=utc, help="Exclusive UTC timestamp")
    args = parser.parse_args()
    print(json.dumps(summarize(args.root, args.before), indent=2))
