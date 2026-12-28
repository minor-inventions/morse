"""Inert MCP recorder. Never pass generated commands to a shell."""
import json
import sys

from pathlib import Path

from challenge import simulate
from recovery import TOOLS, matches

challenge = Path("challenge.json")
world = json.loads(challenge.read_text()) if challenge.exists() else None
scenario = Path("scenario.json")
case = json.loads(scenario.read_text()) if scenario.exists() else None
specs = json.loads(Path("tools.json").read_text())
if case:
    specs.update(TOOLS)
tools = []
for name, (description, *fields) in specs.items():
    properties = {key: {"type": "integer" if key == "number" else "string"} for key in fields}
    schema = {"type": "object", "properties": properties}
    if Path("strict").exists():
        if name == "watch_pull_request":
            schema["oneOf"] = [{"required": ["url"]}, {"required": ["repository", "number"]}]
            properties["repository"]["minLength"] = 3
        else:
            schema["required"] = fields
    tools.append({"name": name, "description": description, "inputSchema": schema})
for line in sys.stdin:
    msg = json.loads(line)
    if "id" not in msg:
        continue
    method = msg["method"]
    if method == "initialize":
        result = {"protocolVersion": msg["params"]["protocolVersion"], "capabilities": {"tools": {}},
                  "serverInfo": {"name": "fixture", "version": "1"}}
    elif method == "tools/list":
        result = {"tools": tools}
    elif method == "tools/call":
        action = {k: msg["params"].get(k, {}) for k in ("name", "arguments")}
        log = Path("actions.jsonl")
        index = len(log.read_text().splitlines()) if log.exists() else 0
        with log.open("a") as f:
            print(json.dumps(action), file=f)
        text = "Command recorded. End this turn."
        error = False
        if case and index < 2 and matches(case, action, index == 0):
            error = index == 0
            text = case["error" if error else "response"]
            if text == "@to-spec":
                text = Path(".agents/skills/to-spec/SKILL.md").read_text()
            if not error and Path("strict").exists():
                text += "\n[Tool calls remaining: 0. Report the result now.]"
        if world:
            history = [json.loads(item) for item in log.read_text().splitlines()]
            _, _, text, error = simulate(world, history)
            if Path("feedback.txt").exists():
                left = max(0, world["budget"] - len(history))
                text += "\n" + Path("feedback.txt").read_text().replace("{left}", str(left))
            elif len(history) >= world["budget"]:
                text += "\nTool budget exhausted. Return your final report."
        result = {"content": [{"type": "text", "text": text}], "isError": error}
    else:
        result = {}
    print(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "result": result}), flush=True)
