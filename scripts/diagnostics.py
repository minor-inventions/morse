"""Inspect metadata without loading history or launching Morse."""

import argparse
import collections
import datetime as dt
import json
import os
from pathlib import Path
import re
import sys
import uuid
import zipfile

import diagnostic_health as health
import diagnostic_investigation as investigation

UTC = dt.timezone.utc
BAD = {"failed", "degraded", "interrupted"}
OUTCOMES = BAD | set("running playback passedThrough clarification committed recovered stopped".split())
HINTS = {
    "audio": "DictationSession.swift", "transcribe": "Pipeline.swift", "cleanup": "Pipeline.swift",
    "paste": "DictationSession+Paste.swift", "modelLoad": "SpeechModels.swift", "download": "LocalLibrary.swift",
    "microphone": "AppModel+Setup.swift", "accessibility": "AppModel+Setup.swift",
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
        # Exports from before the Assistant was removed also name a route and whether it was a chat.
        row.setdefault("route", "local")
        row.setdefault("chat", False)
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
        return "interrupted", "Diagnostics.swift"
    events = row["events"]
    issues = [e for e in events if e["code"] in ERRORS and e["stage"] not in ("delivery", "selection")]
    if not issues:
        issues = [e for e in events if e["code"] in ERRORS or e["code"] == "switchedFormat"]
    if not issues:
        return row["outcome"], "Diagnostics.swift"
    e = issues[-1]
    code = e.get("quality", e["code"])
    return e["stage"] + "." + code, HINTS.get(e["stage"], "Diagnostics.swift")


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


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["diagnose","failures","trace","health","regressions","investigate","eval-cases"])
    parser.add_argument("--save-cases", action="store_true")
    parser.add_argument("id", nargs="?")
    parser.add_argument("source", nargs="?")
    parser.add_argument("--build")
    parser.add_argument("--base-build")
    parser.add_argument("--last")
    parser.add_argument("--dev", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_intermixed_args()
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
    require(args.command != "trace" or args.id, "Pass a trace ID")
    inspect(args)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, TypeError, KeyError, AttributeError, OverflowError, RecursionError,
            zipfile.BadZipFile, RuntimeError) as error:
        print(str(error) if type(error) is ValueError else "Unable to read this input", file=sys.stderr)
        sys.exit(2)
