"""Count known Claude Code tool errors locally. Never emit transcript content or IDs."""

import argparse
import json
import re
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

# Match the tool as well as its response so quoted errors in chat don't count.
SIGNATURES = {
    "pull_request_create": {"pr_visibility": "host accepted the PR but does not list it yet"},
    "t3_background_wait": {"wait_missing": "task_not_found"},
    "watch_pull_request": {"watch_arguments": "Pass either url, or both repository and number"},
    "pull_request_read": {"pr_not_linked": "branch has no known PR"},
    "Skill": {"skill_disabled": "disable-model-invocation", "skill_unknown": "Unknown skill:"},
    "Read": {"missing_file": "File does not exist"},
    "Write": {"stale_write": "File has been modified since read"},
    "Edit": {"missing_edit": "String to replace not found"},
    "Bash": {
        "force_delete": "git-guardrails.sh: git branch -D",
        "hard_reset": "git-guardrails.sh: git reset --hard",
        "force_push": "git-guardrails.sh: force-push",
        "remote_delete_or_overwrite": "git-guardrails.sh: this kind of push",
        "format_block": "lint-before-push.sh: CI's swift format lint fails",
        "unmatched_glob": "no matches found:",
        "sleep_poll": "Blocked: sleep ",
        "missing_module": "No module named",
        "missing_path": "No such file or directory",
        "missing_command": "command not found",
        "permission_denied": "Permission denied",
        "git_lock": "cannot lock",
        "push_rejected": "failed to push",
    },
}


def classify(tool, command, error):
    if tool == "Bash" and "src refspec" in error and "does not match any" in error:
        if re.search(r"git push[^\n]*\$\w+:refs/heads/", command):
            return "unbraced_refspec"
    for key, marker in SIGNATURES.get(tool.split("__")[-1], {}).items():
        if marker in error:
            return key
    return "other"


# Second pass only over "other". Labels describe observable evidence. Never
# use a command, path, exception message or arbitrary tool name as an output key.
def residual(tool, command, error):
    tool = tool.split("__")[-1]
    lower = error.lower()
    if tool == "Bash":
        status = re.match(r"Exit code (\d+)\b", error)
        if not status:
            if "git-guardrails.sh" in lower:
                return "restriction", "other_git_hook"
            if "rejected" in lower and "tool use" in lower:
                return "restriction", "tool_rejected"
            if "denied" in lower:
                return "restriction", "permission_timeout" if "timed out" in lower else "command_denied"
            if "outside" in lower and "checkout" in lower:
                return "restriction", "outside_checkout"
            return "ambiguous", "shell_without_status"

        # Long outputs can contain source code and logs. Anchor on diagnostics
        # and the corresponding tool, not stray words like 'error' in stdout.
        code = status.group(1)
        if code == "8" and re.search(r"\bgh pr checks\b", command):
            return "state", "checks_pending"
        if "pull request create failed" in lower and "no commits between" in lower:
            return "diagnostic", "pr_no_commits"
        if "not allowed assistive access" in lower:
            return "restriction", "assistive_access_denied"
        if "Traceback (most recent call last)" in error:
            if "JSONDecodeError" in error:
                return "diagnostic", "json_decode"
            if "AssertionError" in error:
                return "diagnostic", "python_assertion"
            return "diagnostic", "python_exception"
        if "SyntaxError:" in error and "python" in command:
            return "diagnostic", "python_syntax"
        if code == "234" and "invalid argument" in lower and "image" in lower:
            return "diagnostic", "image_invalid_argument"
        if "not mergeable" in lower and "pull request" in lower:
            return "diagnostic", "pr_not_mergeable"
        if "not a git repository" in lower[-250:]:
            return "diagnostic", "outside_git_repo"
        if "operation not permitted" in lower[-250:]:
            return "restriction", "operation_not_permitted"
        if "no such file or directory" in lower[-250:]:
            return "diagnostic", "path_lookup_failed"
        if "is a directory" in lower[-250:]:
            return "diagnostic", "expected_file"
        if "defaults" in command and "does not exist" in lower[-250:]:
            return "state", "defaults_missing"
        if "fatal:" in lower and "git" in command:
            return "diagnostic", "git_fatal"
        if "HTTP 404" in error and "gh " in command:
            return "diagnostic", "github_not_found"
        if "not found" in lower and re.search(r"\bwhich\b", command):
            return "state", "executable_probe"
        if code == "1":
            if not error[status.end():].strip():
                return "ambiguous", "empty_exit_one"
            if re.search(r"\b(grep|rg|ls|find|test|which|diff)\b|\[ -[defsx] ", command):
                return "ambiguous", "exit_one_with_probe"
            return "ambiguous", "exit_one_other"
        return "ambiguous", "other_shell_status"

    if tool == "WebFetch" and "no such tool" in lower:
        return "diagnostic", "tool_unavailable"
    if tool == "WebFetch" and "no data" in lower and "network" in lower:
        return "diagnostic", "fetch_no_data"
    if tool == "app_batch" and "not run" in lower:
        return "state", "batch_incomplete"
    if tool == "app_click" and "failed" in lower and "moved" in lower:
        return "diagnostic", "ui_moved"
    if tool in {"navigate", "javascript_tool", "computer"} and "tab is" in lower:
        return "state", "tab_state"
    if tool == "pull_request_create" and "invalid" in lower:
        return "diagnostic", "pr_invalid"
    if tool == "pull_request_merge" and "already" in lower and "queue" in lower:
        return "state", "merge_already_queued"
    if tool == "pull_request_create" and "no commits between" in lower:
        return "diagnostic", "pr_no_commits"
    if tool == "TaskStop" and "not running" in lower:
        return "state", "task_not_running"
    if tool == "archive_session" and "pinned" in lower and "in use" in lower:
        return "state", "archive_busy"
    if tool == "t3_thread_send" and "steer" in lower and "no running" in lower:
        return "state", "thread_idle"
    if tool == "start_session" and "project" in lower and "host" in lower and "cannot" in lower:
        return "diagnostic", "session_project_host"
    if tool == "navigate" and "window" in lower and "paused" in lower:
        return "state", "window_paused"
    if tool == "Read" and "pdftoppm" in lower and "poppler" in lower:
        return "diagnostic", "pdf_renderer"
    if tool == "archive_session" and "denied" in lower:
        return "restriction", "archive_denied"
    if tool == "start_session" and "only" in lower and "user" in lower:
        return "restriction", "user_only_session"
    if tool in {"navigate", "javascript_tool", "computer", "resize_window"} and "local file" in lower:
        return "restriction", "browser_local_file"
    if tool in {"upload_asset", "request_access"} and "permission" in lower:
        return "restriction", "access_restricted"
    if tool in {"delegate_task", "pull_request_merge", "Monitor"} and (
        "invalid" in lower or "inputvalidationerror" in lower
    ):
        return "diagnostic", "invalid_tool_input"
    if tool == "publish_files" and "HTTP 409" in error:
        return "diagnostic", "publish_conflict"
    if tool in {"app_batch", "app_click", "navigate", "computer", "javascript_tool", "WebFetch"}:
        return "ambiguous", "desktop_or_web"
    return "ambiguous", "other_tool"


def timestamp(value):
    dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def summarize(root, before=None):
    groups = defaultdict(Counter)
    group_sessions = defaultdict(set)
    counts = Counter()
    sessions = defaultdict(set)
    seen = set()
    totals = Counter()
    for project in sorted(root.glob("*morse*")):
        # Scratchpad demo projects embed their parent's path in their name.
        if "-scratchpad-" in project.name:
            continue
        for path in project.rglob("*.jsonl"):
            totals["files"] += 1
            calls = {}
            with path.open("rb") as stream:
                for line in stream:
                    if b'"tool_use"' not in line and b'"tool_result"' not in line:
                        continue
                    try:
                        event = json.loads(line)
                    except ValueError:
                        totals["invalid_lines_with_tool_marker"] += 1
                        continue
                    if before and event.get("timestamp"):
                        try:
                            if timestamp(event["timestamp"]) >= before:
                                continue
                        except (KeyError, ValueError, AttributeError):
                            totals["invalid_timestamp"] += 1
                            continue
                    blocks = (event.get("message") or {}).get("content")
                    if not isinstance(blocks, list):
                        continue
                    for block in blocks:
                        if not isinstance(block, dict):
                            continue
                        if block.get("type") == "tool_use":
                            command = (block.get("input") or {}).get("command", "")
                            calls[block["id"]] = block["name"], command
                        if block.get("type") != "tool_result" or not block.get("is_error"):
                            continue
                        if before and not event.get("timestamp"):
                            totals["undated_errors_included"] += 1
                        call_id = block.get("tool_use_id")
                        if call_id not in calls:
                            totals["unpaired_errors"] += 1
                            continue
                        if call_id in seen:
                            totals["duplicate_errors"] += 1
                            continue
                        seen.add(call_id)
                        inputs = (*calls[call_id], str(block.get("content")))
                        key = classify(*inputs)
                        if key == "other":
                            category, signal = residual(*inputs)
                            groups[category][signal] += 1
                            group_sessions[category, signal].add(event.get("sessionId") or path.stem)
                        counts[key] += 1
                        sessions[key].add(event.get("sessionId") or path.stem)
    return {
        "coverage": dict(totals, unique_errors=len(seen)),
        "residual": {
            category: {
                "events": sum(signals.values()),
                "signals": {
                    signal: {"events": count, "sessions": len(group_sessions[category, signal])}
                    for signal, count in signals.most_common()
                },
            }
            for category, signals in groups.items()
        },
        "signals": {
            key: {"events": count, "sessions": len(sessions[key])}
            for key, count in counts.most_common()
        },
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / ".claude/projects")
    parser.add_argument("--before", type=timestamp, help="Exclusive UTC cutoff for tool events")
    args = parser.parse_args()
    if not args.root.is_dir():
        parser.error("Claude projects directory unavailable")
    print(json.dumps(summarize(args.root, args.before), indent=2))
