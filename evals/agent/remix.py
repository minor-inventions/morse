"""Change visible wording and identifiers together without changing state transitions."""
import json
import re
from copy import deepcopy
from pathlib import Path

RULES = json.loads(Path(__file__).with_suffix(".json").read_text())


def transform(name, source):
    rule = RULES[name.split("_", 1)[0]]
    replacements = rule["replace"]
    pattern = re.compile(r"(?<!\w)(?:" + "|".join(map(re.escape, replacements)) + r")(?!\w)")

    def replace(value):
        return pattern.sub(lambda match: replacements[match.group()], value) if replacements else value

    case = deepcopy(source)
    case["prompt"] = rule["request"]
    case["format"] = replace(case["format"])
    case["answer"] = {replace(key): replace(value) for key, value in case["answer"].items()}
    for event in case["events"]:
        event["result"] = replace(event["result"])
        event["args"] = {k: replace(v) for k, v in event["args"].items()}
    return case
