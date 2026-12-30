"""Run Morse's deterministic checks and combine optional release evidence."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import diagnostic_health

SUITES = {
    "dictation": ["WordErrorTests", "PipelineTests", "DictationSessionTests", "PasteTargetTests"],
    "visuals": ["VisualVersionsTests", "VisualConversationTests", "VisualBenchmarkTests", "VisualRoutingTests", "VisualSessionTests", "VisualIntegrationTests", "VisualFlowTests",
                "VisualSceneTests", "VisualInteractionTests", "VisualQualityTests", "VisualGuideTests"],
    "assistant": ["AgentRunTests", "AgentSessionTests", "RichReplyTests"],
    "setup": ["SetupTests", "SetupPracticeTests", "PrivacyEntryTests", "SpeechModelSwitchingTests"],
    "diagnostics": ["VisualDiagnosticsTests", "DiagnosticScenarioTests"],
}
SPEECH_METRICS = {"modelOpenMs", "transcribeP95Ms", "proseWERPercent", "proseNamesWERPercent",
                  "fastNamesCodeWordsWrong", "gateMissed"} | {
    name + metric for name in ("synthetic", "holdout") for metric in (
        "WERPercent", "PlainWERPercent", "CodeWordsWrong", "CodeWordsWrittenWrong",
        "CodeWordsMisheard", "NamesCodeWordsMisheard")
}
VISUALS = "plane servers edit flight cycle story family chart bars room art poster trails recipe rhythm diff signed kite portions".split()


def visual_results(path):
    if not path.is_file() or path.stat().st_size > 65536:
        raise ValueError("Expected the standard visual results.txt")
    lines = path.read_text().splitlines()
    if not lines or lines[-1] != "done":
        raise ValueError("Visual evaluation did not finish")
    failed = []
    for name in VISUALS:
        expected = [i for i, line in enumerate(lines) if line.startswith(name + " expects ")]
        rendered = [i for i, line in enumerate(lines) if line.startswith(name + " rendered ")]
        if len(expected) != 1 or rendered != [expected[0] + 1]:
            failed.append(name)
    return dict(status="failed" if failed else "passed", passed=len(VISUALS)-len(failed),
                total=len(VISUALS), failed=failed)


def field_report(args):
    command = [sys.executable, str(Path(__file__).with_name("diagnostics.py"))]
    if args.baseline:
        command.extend(["regressions", args.baseline])
        if args.base_build:
            command.extend(["--base-build", args.base_build])
    else:
        command.append("health")
    if args.current:
        command.append(args.current)
    if args.dev:
        command.append("--dev")
    if args.build:
        command.extend(["--build", args.build])
    proc = subprocess.run(command + ["--json"], capture_output=True, text=True)
    if proc.returncode not in (0, 1, 3):
        raise ValueError(proc.stderr.strip() or "Unable to read diagnostic export")
    return json.loads(proc.stdout)


def validate_scoreboard(folder, model):
    for name in ("synthetic", "holdout", "prose", "cleanup", "synthetic-names", "holdout-names",
                 "prose-names", "fast-names"):
        path = folder / (name + ".json")
        if not path.is_file() or path.stat().st_size > 2_000_000:
            raise ValueError("Expected a complete speech scoreboard")
        summary = json.loads(path.read_bytes())
        if not isinstance(summary, dict) or summary.get("set") != name.split("-")[0]:
            raise ValueError("Unexpected speech evaluation set")
        if summary.get("model") != model.replace("-", " ").title():
            raise ValueError("Scoreboard model mismatch. Select the matching --model.")


def accuracy(args):
    folder = args.scoreboard_dir
    if folder:
        validate_scoreboard(folder, args.model)
        command = ["swift", "scripts/scoreboard.swift", str(folder), "saved", "saved",
                   "docs/quality/budgets.json", args.model]
    else:
        Path(".build").mkdir(exist_ok=True)
        folder = tempfile.mkdtemp(prefix="quality-", dir=".build")
        command = ["just", "scoreboard", "--out", os.path.relpath(folder), "--model", args.model]
    proc = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                          env=dict(os.environ, MORSE_QUALITY_METRICS="1"))
    lines = [line for line in proc.stdout.splitlines() if line.startswith("MORSE_METRICS=")]
    if len(lines) != 1:
        if not args.scoreboard_dir:
            print(proc.stdout[-1500:], file=sys.stderr)
        raise ValueError("Speech evaluation did not produce metrics")
    report = json.loads(lines[0].split("=", 1)[1])
    if not SPEECH_METRICS.issubset(report["metrics"]):
        raise ValueError("Incomplete speech scoreboard")
    report["folder"] = str(folder)
    report["status"] = "failed" if proc.returncode or report["violations"] else "passed"
    return report


def coverage(path):
    """Read the same Swift Testing results locally and in CI, without rerunning suites."""
    from collections import Counter
    import xml.etree.ElementTree as ET

    swift = path.with_name(path.stem + "-swift-testing.xml")
    path = swift if swift.exists() else path
    try:
        root = ET.parse(path).getroot()
    except (ET.ParseError, OSError):
        return dict(status="failed", error="Missing or unreadable Swift Testing results")
    counts = Counter()
    failures = []
    for test in root.iter("testcase"):
        suite = test.get("classname", "").split(".")[-1]
        if test.find("skipped") is not None:
            continue
        if test.find("failure") is not None or test.find("error") is not None:
            failures.append(suite + "." + test.get("name", "unknown"))
        else:
            counts[suite] += 1
    areas = {area: sum(counts[s] for s in suites) for area, suites in SUITES.items()}
    missing = sorted(s for suites in SUITES.values() for s in suites if not counts[s])
    return dict(status="failed" if failures or missing else "passed", areas=areas,
                passed=sum(areas.values()), missing=missing, failures=failures)


def swift_checks():
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "quality.xml"
        selected = "|".join(s for suites in SUITES.values() for s in suites)
        proc = subprocess.run(["just", "test", "--filter", r"\.(" + selected + ")/",
                               "--xunit-output", str(path)], stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True)
        result = coverage(path)
        if proc.returncode or result["status"] == "failed":
            print(proc.stdout[-2500:], file=sys.stderr)
            result["status"] = "failed"
        return result


def cli_checks():
    proc = subprocess.run([sys.executable, "-m", "unittest", "test_diagnostics", "test_quality"],
                          cwd="scripts", capture_output=True, text=True)
    count = re.search(r"Ran (\d+) tests?", proc.stderr)
    passed = not proc.returncode and count and int(count[1]) > 0
    if not passed:
        print(proc.stderr[-2500:], file=sys.stderr)
    return dict(status="passed" if passed else "failed", tests=int(count[1]) if count else 0)


def status(report):
    states = {section["status"] for section in report.values()}
    if states & {"regression", "failed"}:
        return "failed", 1
    if "insufficient" in states:
        return "insufficient", 3
    return "passed", 0


def display(report):
    print("Quality checks", report["status"])
    for name, result in report["checks"].items():
        print(name, result["status"])
        if result.get("failures"):
            print("  Failed", *result["failures"])
        if "error" in result:
            print(" ", result["error"])
        if result.get("missing"):
            print("  Missing suites", *result["missing"])
        if "tests" in result:
            print(" ", result["tests"], "tests")
        for area, counts in result.get("areas", {}).items():
            print(" ", area, counts)
        if name == "visualResults" and "total" in result:
            print(" ", result["passed"], "of", result["total"], "rendered and validated")
            if result["failed"]:
                print("  Failed cases", *result["failed"])
        if name == "accuracy" and "metrics" in result:
            print(" ", result["model"], result["folder"])
            for metric in ("syntheticWERPercent", "holdoutWERPercent", "proseWERPercent", "transcribeP95Ms"):
                print(" ", metric, round(result["metrics"][metric], 2))
            for violation in result["violations"]:
                print(" ", violation)
        if name == "field" and "groups" in result:
            diagnostic_health.display(result, False, exit_on_alert=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ci-results", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("current", nargs="?", help="current diagnostics ZIP or JSON")
    parser.add_argument("--baseline", help="earlier diagnostics ZIP or JSON")
    parser.add_argument("--dev", action="store_true", help="include local Morse Dev health")
    parser.add_argument("--build")
    parser.add_argument("--base-build")
    parser.add_argument("--visual-results", type=Path, help="standard 19-case visual results.txt")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--accuracy", action="store_true", help="run the local speech scoreboard")
    mode.add_argument("--scoreboard-dir", type=Path, help="check a saved speech scoreboard")
    parser.add_argument("--model", default="parakeet-unified",
                        choices=["parakeet-unified", "parakeet-clean", "parakeet-verbatim", "parakeet-ultra",
                                 "parakeet-multilingual", "cohere-nano"])
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    if args.ci_results:
        result = coverage(args.ci_results)
        print(json.dumps(result))
        return int(result["status"] != "passed")
    if (args.dev and args.current) or (args.baseline and not args.current):
        parser.error("Use a current export for comparisons or --dev alone for local health")
    if (args.base_build and not args.baseline) or (args.build and not (args.current or args.dev)):
        parser.error("Build filters need corresponding diagnostic sources")
    checks = {name: {"status": "not_run"} for name in ("accuracy", "visualResults", "field")}
    if args.current or args.dev:
        checks["field"] = field_report(args)
    if args.visual_results:
        checks["visualResults"] = visual_results(args.visual_results)
    if args.accuracy or args.scoreboard_dir:
        checks["accuracy"] = accuracy(args)
    checks["swift"] = swift_checks()
    checks["cli"] = cli_checks()
    outcome, code = status(checks)
    report = dict(schema=1, status=outcome, checks=checks)
    if args.json:
        print(json.dumps(report, sort_keys=True))
    else:
        display(report)
    return code


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        print(error, file=sys.stderr)
        sys.exit(2)
