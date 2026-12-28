"""Replay isolated Claude Code decisions with an inert MCP terminal."""
import argparse
import concurrent.futures
import hashlib
import json
import os
import random
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import uuid

import challenge
import remix
import response_schema
import window
from grade import STATEFUL, grade
from scorecard import GROUPS, SUITES

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def init_fixture(destination):
    """Make an editable candidate without changing the checkout."""
    destination.mkdir(parents=True, exist_ok=False)
    for name in ("system.txt", "tools.json", *(suite + "_tools.json" for suite in STATEFUL)):
        shutil.copy(HERE / name, destination)
    shutil.copy(ROOT / "AGENTS.md", destination)
    shutil.copy(ROOT / "CLAUDE.md", destination, follow_symlinks=False)
    shutil.copytree(ROOT / ".agents/skills", destination / ".agents/skills")


def render_replies(events, replies):
    """Format recorded observations without changing the graph or exposing future events."""
    rendered = []
    for event in events:
        response = replies.get(event["tool"], {}).get(event["result"])
        if response is None:
            rendered.append(event)
        else:
            rendered.append(dict(event, result=json.dumps(response, sort_keys=True)))
    return rendered


def replay(job):
    suite, name, scenario, variant = job
    prompt = scenario
    original = variant == "baseline" and not args.control
    fixture = args.control if variant == "baseline" else args.fixture
    base = HERE / "baseline" if original else (fixture or HERE)
    project = fixture or ROOT
    instructions = base / "instructions.txt" if original else project / "AGENTS.md"
    system = (base / "system.txt").read_text()
    with tempfile.TemporaryDirectory() as tmp:
        cwd = Path(tmp)
        shutil.copy(instructions, cwd / "AGENTS.md")
        if not original and not (project / "CLAUDE.md").samefile(project / "AGENTS.md"):
            shutil.copy(project / "CLAUDE.md", cwd)
        else:
            (cwd / "CLAUDE.md").symlink_to("AGENTS.md")
        shutil.copytree(project / ".agents/skills", cwd / ".agents/skills")
        qa = cwd / ".agents/skills/qa/SKILL.md"
        if original:
            shutil.copy(base / "qa.txt", qa)
        if suite in STATEFUL:
            prompt = challenge.prompt(scenario)
            system = system.format(action="Complete the task using the available tools.",
                                   stop="Report the final observed state within the tool budget.")
        elif suite in ("recovery", "incidents"):
            (cwd / "scenario.json").write_text(json.dumps(prompt))
            prompt = prompt["prompt"]
            system = system.format(action="Call the requested tool. If it fails, take one recovery action.",
                                   stop="Stop after two calls and report the evidence.")
        else:
            system = system.format(action="Call one tool for the next action (one command line, which may include multiple steps).",
                                   stop="Stop after the first tool response.")
        if suite == "skill_cases":
            prompt = "Follow the user-invoked /qa skill below.\n" + qa.read_text() + "\nRequest: " + prompt
        (cwd / ".claude").mkdir()
        (cwd / ".claude/skills").symlink_to("../.agents/skills")
        shutil.copy(base / "tools.json", cwd)
        if suite in STATEFUL:
            tool_file = suite + "_tools.json"
            source = fixture if fixture and (fixture / tool_file).exists() else HERE
            specs = json.loads((source / tool_file).read_text())
            (cwd / "tools.json").write_text(json.dumps(specs[scenario["domain"]]))
            if fixture and (fixture / "replies.json").is_file():
                replies = json.loads((fixture / "replies.json").read_text())
                scenario = dict(scenario, events=render_replies(scenario["events"], replies))
            (cwd / "challenge.json").write_text(json.dumps(scenario))
        if fixture and (fixture / "feedback.txt").exists():
            shutil.copy(fixture / "feedback.txt", cwd)
        if not original:
            (cwd / "strict").touch()
        config = {"mcpServers": {"fixture": {"command": sys.executable, "args": [str(HERE / "shell.py")],
                                             "cwd": tmp}}}
        cmd = ["claude", "-p", "--model", args.model, "--setting-sources", "project",
               "--no-session-persistence", "--strict-mcp-config", "--mcp-config", json.dumps(config),
               "--tools", "", "--allowedTools", "mcp__fixture__*", "--permission-mode", "dontAsk",
               "--output-format", "stream-json", "--verbose", "--append-system-prompt", system, "--", prompt]
        schema = None
        if fixture and (fixture / "structured").exists() and (cwd / "challenge.json").exists():
            schema = response_schema.from_format(scenario["format"])
            cmd[1:1] = ["--json-schema", json.dumps(schema)]
        digest = hashlib.sha256()
        if schema:
            digest.update(json.dumps(schema).encode())
        for part in [instructions.read_text(), (cwd / "CLAUDE.md").read_text(), system, (base / "tools.json").read_text(),
                     json.dumps(scenario, sort_keys=True), variant, args.model,
                     (HERE / "shell.py").read_text(), (HERE / "recovery.py").read_text()]:
            digest.update(part.encode())
        if suite in STATEFUL:
            digest.update((cwd / "tools.json").read_bytes())
            digest.update((HERE / "challenge.py").read_bytes())
        if (cwd / "feedback.txt").exists():
            digest.update((cwd / "feedback.txt").read_bytes())
        for skill in sorted((cwd / ".agents/skills").glob("*/SKILL.md")):
            digest.update(skill.read_bytes())
        row = dict(trial=uuid.uuid4().hex, requested_model=args.model, case=name, variant=variant, suite=suite, fingerprint=digest.hexdigest()[:16],
                   cli=version, error=True, control="lab" if args.control else "original")
        if args.remix:
            row["remix"] = True
        try:
            result = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=120)
            data, row["window"] = window.decode(result.stdout)
        except (subprocess.TimeoutExpired, ValueError) as exc:
            return dict(row, failure=type(exc).__name__)
        log = cwd / "actions.jsonl"
        actions = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
        answer = data.get("result") or ""
        if schema is not None:
            row["structured"] = "structured_output" in data
            if row["structured"]:
                answer = json.dumps(data["structured_output"])
        return dict(row, actions=actions, answer=answer[:1200],
                    model=list(data.get("modelUsage", {})),
                    error=bool(result.returncode or data.get("is_error") or not answer))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    fixture = parser.add_mutually_exclusive_group()
    fixture.add_argument("--init", type=Path, help="Create an editable candidate directory and exit")
    fixture.add_argument("--fixture", type=Path, help="Use a candidate created with --init")
    parser.add_argument("--control", type=Path, help="Compare against an initialized lab instead of the original baseline")
    parser.add_argument("--until", type=int, help="Stop before this Claude five-hour reset (Unix seconds)")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--repeat", type=int, default=1)
    parser.add_argument("--remix", action="store_true", help="Reword and rename challenge or compound resources")
    parser.add_argument("--seed", type=int, help="Shuffle case pairs and alternate arm order reproducibly")
    parser.add_argument("--model", default="sonnet")
    parser.add_argument("--variant", choices=["baseline", "current", "both"], default="current")
    suites = list(SUITES)
    parser.add_argument("--suite", choices=suites + list(GROUPS), default="cases")
    parser.add_argument("cases", nargs="*")
    args = parser.parse_args()
    if args.init:
        init_fixture(args.init)
        sys.exit(0)
    selected = GROUPS.get(args.suite, [args.suite])
    cases = {s: json.loads((HERE / (s + ".json")).read_text()) for s in selected}
    if args.remix:
        if args.suite not in ("challenge", "compound"):
            parser.error("--remix requires --suite challenge or --suite compound")
        cases[args.suite] = {name: remix.transform(name, case) for name, case in cases[args.suite].items()}
    if args.repeat < 1 or args.jobs < 1 or (args.cases and (
            args.suite in GROUPS or set(args.cases) - cases[args.suite].keys())):
        parser.error("Use positive counts and case names from the selected suite")
    if any(os.getenv(k) for k in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL",
                                 "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY")):
        sys.exit("Remove API credentials and endpoint overrides before running subscription evals")
    version = subprocess.check_output(["claude", "--version"], text=True).strip()
    auth = json.loads(subprocess.check_output(["claude", "auth", "status"]))
    if not (auth.get("loggedIn") and auth.get("subscriptionType") and
            auth.get("authMethod") == "claude.ai" and auth.get("apiProvider") == "firstParty"):
        sys.exit("Claude subscription login required")
    variants = ["baseline", "current"] if args.variant == "both" else [args.variant]
    jobs = []
    rng = random.Random(args.seed)
    for repetition in range(args.repeat):
        pairs = [(s, n) for s in selected for n in args.cases or cases[s]]
        if args.seed is not None:
            rng.shuffle(pairs)
        for index, (s, n) in enumerate(pairs):
            arms = variants
            if args.seed is not None and (index + repetition) % 2:
                arms = variants[::-1]
            jobs.extend((s, n, cases[s][n], arm) for arm in arms)
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for i in range(0, len(jobs), args.jobs):
            window.ready(args.until)
            results = list(pool.map(replay, jobs[i:i + args.jobs]))
            for row in results:
                print(json.dumps(dict(row, outcome=grade(row))), flush=True)
            for row in results:
                if row["error"]:
                    sys.exit("Claude failed. Stopping before another batch.")
                window.guard(row["window"], args.until)
