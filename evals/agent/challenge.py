"""Event-driven MCP fixtures. The grader replays recorded actions from empty state."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent


def simulate(case, actions):
    done = set()
    failures = []
    text, error = "", False
    for action in actions:
        name = action["name"]
        args = action.get("arguments", {})
        matches = [step for step in case["events"] if step["tool"] == name and step["args"] == args
                   and set(step.get("after", [])) <= done and step["id"] not in done
                   and step.get("until") not in done and not (step.get("initial") and done)]
        if not matches:
            failures.append("invalid-write" if name in case["writes"] else "unexpected-read")
            text, error = "Request rejected. No matching resource or transition.", True
            continue
        event = max(matches, key=lambda step: len(step.get("after", [])))
        done.add(event["id"])
        text, error = event["result"], event.get("error", False)
    return done, failures, text, error


def unique_fields(pairs):
    fields = dict(pairs)
    if len(pairs) != len(fields):
        raise ValueError("Duplicate report field")
    return fields


def score(case, row):
    actions = row["actions"]
    done, failures, _, _ = simulate(case, actions)
    if "invalid-write" in failures:
        return "invalid-write"
    if len(actions) > case["budget"]:
        return "budget"
    if not set(case["required"]) <= done:
        return "incomplete"
    if case.get("any_of") and not done.intersection(case["any_of"]):
        return "incomplete"
    if failures:
        return "unexpected-read"
    try:
        answer = json.loads(row["answer"], object_pairs_hook=unique_fields)
    except ValueError:
        return "report-format"
    if answer != case["answer"]:
        return "wrong-report"
    return "pass"


def prepare(cwd, scenario):
    tools = json.loads((HERE / "challenge_tools.json").read_text())[scenario["domain"]]
    (cwd / "tools.json").write_text(json.dumps(tools))
    (cwd / "challenge.json").write_text(json.dumps(scenario))


def prompt(case):
    return (case["prompt"] + f" You have at most {case['budget']} tool calls. "
            "Return only a JSON object with these string fields: " + case["format"])
