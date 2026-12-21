"""Inspect metadata without loading chat history. Only explicit replay launches Morse Dev."""

import argparse
import collections
import datetime as dt
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import uuid
import zipfile

import diagnostic_health as health
import diagnostic_investigation as investigation

UTC = dt.timezone.utc
BAD = {"failed", "degraded", "interrupted"}
OUTCOMES = BAD | set("running playback passedThrough clarification committed recovered stopped".split())
EXPECT = "rendered invalid incomplete limit control stages visibility motion slider assembly joint rewind".split()
HINTS = {
    "audio": "DictationSession.swift", "transcribe": "Pipeline.swift", "cleanup": "Pipeline.swift",
    "paste": "DictationSession+Paste.swift", "modelLoad": "SpeechModels.swift", "download": "LocalLibrary.swift",
    "microphone": "AppModel+Setup.swift", "accessibility": "AppModel+Setup.swift", "screen": "AppModel+Setup.swift",
    "control": "DoCoordinator+Ready.swift", "planner": "AgentSession.swift",
    "privacy": "VisualSession.swift", "routing": "VisualRoute.swift",
    "generation": "VisualSession.swift", "validation": "Flow.swift",
    "renderer": "GeneratedRenderer.swift", "selection": "GeneratedScene.swift",
    "delivery": "DoCoordinator+Visual.swift", "spatial": "GeneratedScene.swift",
}
ERRORS = set("permissionMissing appChanged appUnknown copyForLater failed denied mismatch interrupted noWords digitalSilence copyFailed copied discarded inputUnconfirmed noProgress unavailable blocked stale invalid incomplete limit amounts rejected displayFailed notSetUp badKey badModel busy offline unreachable timeout refused cutOff server unknown".split())


def require(condition, message="Invalid diagnostic data"):
    if not condition:
        raise ValueError(message)


def read(path):
    require(path.is_file() and path.stat().st_size <= 8_000_000, "Expected a file up to 8 MB")
    if path.suffix.lower() != ".zip":
        return json.loads(path.read_bytes())
    with zipfile.ZipFile(path) as archive:
        require(sorted(archive.namelist()) == ["manifest.json", "traces.json"], "Unexpected ZIP members")
        def member(name, limit):
            info = archive.getinfo(name)
            require(info.file_size <= limit and info.compress_type in (0, 8))
            return json.loads(archive.read(info))
        require(member("manifest.json", 4096)["schema"] == "1", "Unsupported manifest")
        return member("traces.json", 4_000_000)


def stamp(value):
    if type(value) in (int, float):
        return dt.datetime(2001, 1, 1, tzinfo=UTC) + dt.timedelta(seconds=value)
    date = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(date.tzinfo is not None)
    return date.astimezone(UTC)


def records(data):
    require(data.get("schema") == 1, "Unsupported trace schema")
    rows = data["records"]
    require(isinstance(rows, list) and len(rows) <= 100)
    seen = set()
    for row in rows:
        key = str(uuid.UUID(row["id"]))
        require(key not in seen and row["outcome"] in OUTCOMES)
        seen.add(key)
        row["id"] = key
        row["started"] = stamp(row["started"]).isoformat()
        require(row["route"] in ("draw", "edit", "explain", "guide", "act", "local", "clarify"))
        require(type(row["chat"]) is bool and isinstance(row["events"], list) and len(row["events"]) <= 80)
        require(set(row) <= set("id chat durationMS events model outcome provider route started kind feature build".split()))
        require(row.get("feature", "visual") in ("visual", "dictation", "practice", "assistant", "onboarding",
                                                  "permissions", "speechModel", "download"))
        require(re.fullmatch(r"[0-9.]{1,32}", row.get("build", "0")))
        for name in ["model", "provider", "kind"]:
            require(re.fullmatch(r"[a-zA-Z0-9 ./_+-]{1,100}", row.get(name, "other")))
        require(type(row.get("durationMS", 0)) is int and row.get("durationMS", 0) >= 0)
        for event in row["events"]:
            require(set(event) <= set("ms stage code quality attempt bytes spanMS".split()))
            for name in ("stage", "code", "quality"):
                require(re.fullmatch("[A-Za-z]{1,32}", event.get(name, "none")))
            for name in ("ms", "attempt", "bytes", "spanMS"):
                require(type(event.get(name, 0)) is int and event.get(name, 0) >= 0)
            require("stage" in event and "code" in event and "ms" in event)
    return rows


def select(rows, prefix):
    require(re.fullmatch("[a-fA-F0-9-]{4,36}", prefix), "Use at least four UUID characters")
    hits = {r["id"].lower() for r in rows if r["id"].lower().startswith(prefix.lower())}
    require(len(hits) == 1, "No matching trace or ambiguous prefix")
    return [r for r in rows if r["id"].lower() in hits]


def finding(row):
    if row["outcome"] == "interrupted" and not any(e["code"] == "interrupted" for e in row["events"]):
        return "interrupted", "VisualDiagnostics.swift"
    events = row["events"]
    issues = [e for e in events if e["code"] in ERRORS and e["stage"] not in ("delivery", "selection")]
    if not issues:
        issues = [e for e in events if e["code"] in ERRORS or e["code"] == "switchedFormat"]
    if not issues:
        return row["outcome"], "DoCoordinator+Visual.swift"
    e = issues[-1]
    code = e.get("quality", e["code"])
    if row.get("feature") == "assistant":
        if e["stage"] == "privacy":
            return "privacy." + code, "AgentRun.swift"
        if e["stage"] in ("audio", "transcribe", "microphone"):
            return e["stage"] + "." + code, "DoCoordinator+Take.swift"
        if e["stage"] in ("screen", "accessibility"):
            return e["stage"] + "." + code, "DoCoordinator+Ready.swift"
    source = "SpatialQuality.swift" if "quality" in e else HINTS.get(e["stage"], "DoCoordinator+Visual.swift")
    return e["stage"] + "." + code, source


def inspect(args):
    if args.source:
        paths = [Path(args.source)]
    else:
        home = Path.home() / "Library/Application Support"
        apps = ["Morse Dev"] if args.dev else ["Morse", "Morse Dev"]
        paths = [home / app / "visual-diagnostics.json" for app in apps]
        paths = [p for p in paths if p.is_file()][:1]
        require(paths, "No saved diagnostics. Export Diagnostics from Morse and pass the ZIP.")
    rows = records(read(paths[0]))
    if args.last:
        match = re.fullmatch(r"([1-9][0-9]{0,4})([mhd])", args.last)
        require(match, "Use --last 15m, 1h or 7d")
        cutoff = dt.datetime.now(UTC) - dt.timedelta(seconds=int(match[1]) * {"m":60,"h":3600,"d":86400}[match[2]])
        rows = [r for r in rows if stamp(r["started"]) >= cutoff]
    rows.reverse()  # Records started in the same exported second retain insertion order.
    rows.sort(key=lambda r: r["started"], reverse=True)
    if args.command == "investigate":
        if args.build:
            rows = [r for r in rows if r.get("build") == args.build]
            require(rows, "No records for that build")
        return investigation.display(investigation.investigate(rows, finding), args.json, args.save_cases)
    if args.command in ("health", "regressions"):
        previous = records(read(Path(args.id))) if args.command == "regressions" else None
        def sample(items, build):
            if build:
                items = [r for r in items if r.get("build") == build]
                require(items, "No records for that build")
            builds = sorted({r.get("build", "legacy") for r in items})
            require(previous is None or len(builds) <= 1, "Mixed builds. Specify --base-build and/or --build.")
            return items, builds
        rows, builds = sample(rows, args.build)
        base_builds = []
        if previous is not None:
            previous, base_builds = sample(previous, args.base_build)
        result = health.report(rows, finding, previous)
        result.update(builds=builds, baselineBuilds=base_builds)
        return health.display(result, args.json)
    if args.command == "trace":
        row = select(rows, args.id)[0]
        if args.json:
            print(json.dumps(row))
        else:
            print(row["id"], row["started"], row.get("feature","visual"), row.get("provider","other"), row.get("model","other"), row["route"], row["outcome"])
            for event in row["events"]:
                print(f'{event["ms"]:>7} ms', event["stage"], event["code"],
                      " ".join(f"{k}={event[k]}" for k in ("attempt","quality","bytes","spanMS") if k in event))
        return
    failures = []
    for row in rows:
        if row["outcome"] in BAD:
            issue, hint = finding(row)
            failures.append(dict(id=row["id"], started=row["started"], outcome=row["outcome"], signal=issue, inspect=hint))
    if args.json:
        print(json.dumps(dict(total=len(rows), counts=collections.Counter(r["outcome"] for r in rows),
                              failures=failures, latest=[r["id"] for r in rows[:5]])))
        return
    print("Matched", len(rows), "traces")
    if args.command == "diagnose":
        print(dict(collections.Counter(r["outcome"] for r in rows)))
        for row in rows[:5]:
            print(row["started"], row["id"][:8], row.get("feature","visual"), row["route"], row["outcome"], row.get("durationMS", "-"), "ms")
        print("Failure signals", dict(collections.Counter(f["signal"] for f in failures)))
    for item in failures:
        print(item["started"], item["id"][:8], item["outcome"], item["signal"], item["inspect"])


def replay(args):
    data = read(Path(args.source))
    require(data.get("replaySchema") == 1, "Metadata has no scenes. Use a separately saved Morse Replay JSON.")
    items = data["items"]
    require(1 <= len(items) <= 20)
    for item in items:
        require(str(uuid.UUID(item["id"])) == item["id"].lower())
        require(set(item) <= {"id", "attempt", "flow", "program"})
        require(("flow" in item) != ("program" in item))
    if not args.id:
        print(json.dumps([{"id":i["id"], "attempt":i.get("attempt","final")} for i in items]))
        return
    matches = select(items, args.id)
    if args.attempt is not None:
        matches = [i for i in matches if i.get("attempt") == args.attempt]
    elif len(matches) > 1:
        matches = [i for i in matches if "attempt" not in i]
    require(len(matches) == 1, "Choose a captured --attempt or a trace with a final scene")
    item = matches[0]
    payload = json.dumps(item, ensure_ascii=False).encode()
    require(len(payload) <= 524288, "Scene exceeds replay limit")
    expected = args.expect or data.get("expected", "rendered")
    require(expected in EXPECT)
    if args.command == "eval-add":
        root = Path(".context/visual-regressions")
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
        path = root / (str(uuid.UUID(item["id"])) + "-" + str(item.get("attempt", "final")) + ".json")
        with path.open("x") as output:
            json.dump(dict(replaySchema=1, items=[item], expected=expected), output)
        print(json.dumps({"fixture":str(path),"expected":expected}))
        return
    folder = Path(tempfile.mkdtemp(prefix="morse-replay-", dir="/tmp"))
    input_file = folder / "input.json"
    try:
        input_file.write_bytes(payload)
        subprocess.run(["just","snapshots","--here",str(folder),"MORSE_SNAPSHOT_CASE=1"], check=True, stdout=sys.stderr)
        actual = (folder / "outcome.txt").read_text().strip()
    finally:
        input_file.unlink(missing_ok=True)
    result = dict(actual=actual, expected=expected, passed=actual == expected, folder=str(folder))
    if args.baseline:
        before = Path(args.baseline)
        require((before / "outcome.txt").is_file(), "Expected a previous replay directory")
        changed = []
        for name in ["outcome.txt", "render.png", "control.png"] + [f"frame-{i}.jpg" for i in range(4)]:
            a, b = before / name, folder / name
            if a.is_file() != b.is_file() or (a.is_file() and (a.stat().st_size != b.stat().st_size or a.read_bytes() != b.read_bytes())):
                changed.append(name)
        result["changedFiles"] = changed
    print(json.dumps(result))
    if actual != expected:
        raise SystemExit(1)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["diagnose","failures","trace","replay","eval-add","health","regressions","investigate","eval-cases"])
    parser.add_argument("--save-cases", action="store_true")
    parser.add_argument("id", nargs="?")
    parser.add_argument("source", nargs="?")
    parser.add_argument("--build")
    parser.add_argument("--base-build")
    parser.add_argument("--last")
    parser.add_argument("--dev", action="store_true")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--attempt", type=int, choices=range(4))
    parser.add_argument("--expect", choices=EXPECT)
    parser.add_argument("--baseline")
    args = parser.parse_intermixed_args()
    if args.command not in ("replay", "eval-add"):
        require(args.attempt is None and not args.expect and not args.baseline, "Replay options need replay")
    else:
        require(not args.dev and not args.last, "Use a saved capture for replay")
        require(not args.baseline or args.command == "replay", "Only replay accepts a baseline")
    require(not args.save_cases or args.command == "investigate", "Use --save-cases with investigate")
    require(not args.build or args.command in ("health", "regressions", "investigate"), "Unsupported build filter")
    require(not args.base_build or args.command == "regressions", "Use --base-build with regressions")
    if args.command == "regressions":
        require(args.id and args.source and not args.last and not args.dev, "Use regressions BASE CURRENT")
    if args.command == "eval-cases":
        require(args.id and not args.source and not args.dev and not args.last, "Use eval-cases FILE")
        return investigation.run(Path(args.id))
    if args.command in ("diagnose", "failures", "health", "investigate"):
        require(not args.source, "Use one source")
        args.source = args.id
    if args.command in ("replay", "eval-add"):
        if not args.source:
            args.source, args.id = args.id, None
        require(args.source and (args.id or args.command == "replay"), "Use ID and replay file")
        replay(args)
    else:
        require(args.command != "trace" or args.id, "Pass a trace ID")
        inspect(args)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, TypeError, KeyError, AttributeError, OverflowError, RecursionError,
            zipfile.BadZipFile, RuntimeError, subprocess.CalledProcessError) as error:
        print(str(error) if type(error) is ValueError else "Unable to read or replay this input", file=sys.stderr)
        sys.exit(2)
