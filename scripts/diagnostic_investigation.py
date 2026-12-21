"""Explain recorder evidence locally. Only catalog identifiers reach the Swift test process."""
from collections import Counter
from datetime import datetime
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

CASE_ROOT = Path(".context/diagnostic-cases")

CASES = {
    "appChanged": "A different front app must prevent automatic paste.",
    "appUnknown": "An unknown front process must prevent automatic paste.",
    "postBlocked": "Trusted app with key posting blocked must copy without pressing paste.",
    "accessibilityBlocked": "Untrusted app must copy without pressing paste.",
    "focusMissing": "Missing focus and app changes must prevent automatic paste.",
    "retryAccess": "Repeated permission prompts must reset after a grant.",
    "digitalSilence": "Zero samples must bypass transcription.",
    "noWords": "An empty transcript from audible input must skip paste.",
    "cleanupOffline": "Offline cleanup must preserve the original dictation.",
    "modelFailure": "A failed speech model switch must preserve the working engine.",
    "drawingQuestions": "Questions about the current drawing must answer without starting computer control.",
    "privacyBlock": "A blocked drawing must stop before generation.",
    "providerTimeout": "A timed-out visual planner must return a fallback.",
    "invalidDrawing": "Invalid drawing data must exhaust the bounded retry and fall back.",
    "displayLoss": "Recorder must downgrade a drawing after display loss.",
    "formatFallback": "Recorder must classify a format switch as degraded.",
    "inputUnconfirmed": "Recorder must classify unconfirmed input as a control failure.",
}

RULES = {
    "paste.permissionMissing": ("Paste permission was missing at delivery. Check both macOS grants.", "accessibilityBlocked"),
    "paste.appChanged": ("The front app changed during dictation. Morse prevented paste into the wrong app.", "appChanged"),
    "paste.appUnknown": ("Morse could not verify the destination app. Check front process detection.", "appUnknown"),
    "paste.copyForLater": ("Morse deferred paste. Check for a missing text field or a detached revision.", "focusMissing"),
    "paste.copied": ("Text reached the clipboard. Check focus, app changes and paste permissions.", "focusMissing"),
    "paste.copyFailed": ("Clipboard write failed. Check pasteboard availability.", None),
    "audio.digitalSilence": ("The microphone supplied digital silence. Check mute and the active input.", "digitalSilence"),
    "audio.interrupted": ("Recording ended unexpectedly. Check for a device change or stall.", None),
    "transcribe.noWords": ("Recognition returned no words. Check the signal and speech model.", "noWords"),
    "transcribe.failed": ("Speech processing failed. Check the active speech engine.", None),
    "cleanup.failed": ("Cleanup failed. Check provider availability and credentials.", "cleanupOffline"),
    "modelLoad.failed": ("Speech model loading failed. Check download and engine initialization.", "modelFailure"),
    "modelLoad.mismatch": ("Model verification failed. Check the downloaded files against the pins.", None),
    "control.inputUnconfirmed": ("Input may already have landed. Verify state before retrying.", "inputUnconfirmed"),
    "renderer.displayFailed": ("A delivered drawing lost its display. Inspect renderer lifecycle.", "displayLoss"),
    "accessibility.blocked": ("Accessibility blocked the operation. Recheck the running app's grant.", None),
    "microphone.denied": ("Microphone authorization was denied.", None),
    "download.failed": ("The model download failed. Check the asset and connection.", None),
    "planner.timeout": ("The planner timed out. Check provider and network latency.", None),
    "planner.badKey": ("The planner rejected its credential. Check the selected account.", None),
}


def interpret(row, signal, permissions):
    feature = row.get("feature", "visual")
    if signal in {"paste.copied", "paste.permissionMissing"} and permissions and feature == "dictation":
        checks, launch = permissions
        age = (datetime.fromisoformat(row["started"]) - datetime.fromisoformat(launch["started"])).total_seconds()
        if 0 <= age <= 300 and launch.get("build") == row.get("build"):
            if checks.get("accessibility") == "granted" and checks.get("postEvents") == "blocked":
                return ("Accessibility was granted but key posting was blocked at launch. "
                        "Recheck both grants at paste time.", "postBlocked", "medium", launch["id"])
            if checks.get("accessibility") == "blocked":
                return ("Accessibility was blocked at launch. Check whether it changed before paste.",
                        "accessibilityBlocked", "medium", launch["id"])
    if feature == "assistant":
        if signal == "transcribe.failed":
            return ("Check the speech engine. Older builds also reported short or interrupted recordings here.",
                    None, "low", None)
        advice = {
            "audio.incomplete": "Too little audio to transcribe. Hold the shortcut while speaking, then release it.",
            "audio.limit": "The recording exceeded the assistant time limit. Try a shorter command.",
            "transcribe.noWords": "Recognition ran but returned no words. Check the input and speech model.",
            "screen.blocked": "Morse requested Screen Recording before computer control. Check the grant and retry.",
        }
        if signal in advice:
            return advice[signal], None, "high", None
    if feature == "visual":
        if signal == "privacy.blocked":
            return "Privacy policy stopped the drawing. Verify the screen context.", "privacyBlock", "high", None
        if signal == "generation.timeout":
            return "The drawing provider timed out.", "providerTimeout", "high", None
        if signal.startswith("validation.") and signal.split(".")[1] in {"invalid", "incomplete", "limit"}:
            return "Generated data failed validation. Check the format and size limits.", "invalidDrawing", "high", None
        if any(e["code"] == "switchedFormat" for e in row["events"]) and signal != "renderer.displayFailed":
            return ("Drawing format changed after an unsuccessful attempt. Inspect candidate rejections. "
                    "A separate replay is needed to test the scene.", "formatFallback", "medium", None)
    if signal in RULES:
        message, case = RULES[signal]
        return message, case, "low" if signal == "paste.copied" else "high", None
    return "The trace does not establish a cause. Inspect the event sequence.", None, "low", None


def investigate(rows, finding):
    totals = Counter()
    issues = {}
    permissions = None
    pending = {}
    last_clarification = None

    def add(row, signal, source, explanation):
        message, case, confidence, related = explanation
        feature = row.get("feature", "visual")
        key = (feature, row.get("build"), signal, case)
        item = issues.setdefault(key, dict(feature=feature, build=row.get("build"), signal=signal,
            confidence=confidence, assessment=message, inspect=source, traces=[], evidence=[], scenario=case,
            expected=CASES.get(case)))
        item["traces"].append(row["id"])
        if feature == "visual":
            for event in row["events"]:
                quality = event.get("quality")
                if (event["stage"] == "renderer" and event["code"] == "rejected"
                        and quality in {"control", "stages", "visibility", "motion", "slider", "assembly", "joint", "rewind"}
                        and event.get("attempt") in range(4) and signal == "renderer." + quality):
                    item["replay"] = dict(id=row["id"], attempt=event["attempt"], expect=quality)
        if related and related not in item["evidence"]:
            item["evidence"].append(related)

    for row in reversed(rows):  # The caller sorts newest first, breaking ties by insertion order.
        feature = row.get("feature", "visual")
        if feature in {"visual", "assistant"}:
            previous = last_clarification
            last_clarification = None
            if feature == "visual" and row["route"] == "clarify" and row["outcome"] == "clarification":
                last_clarification = row
                if previous and previous.get("build") == row.get("build") and previous["chat"] == row["chat"]:
                    delta = datetime.fromisoformat(row["started"]) - datetime.fromisoformat(previous["started"])
                    if 0 <= delta.total_seconds() <= 60:
                        add(row, "clarification.repeat", "VisualRoute.swift", (
                            "Repeated drawing clarifications within a minute. Check follow-up routing.",
                            "drawingQuestions", "medium", previous["id"]))
        checks = {e["stage"]: e["code"] for e in row["events"]}
        if feature == "permissions":
            if "setup" in checks:
                permissions = (checks, row)
                pending.clear()
            for stage in ("accessibility", "screen"):
                if checks.get(stage) == "granted":
                    pending.pop(stage, None)
                if checks.get(stage) == "requested":
                    previous = pending.get(stage)
                    if previous and previous.get("build") == row.get("build"):
                        delta = datetime.fromisoformat(row["started"]) - datetime.fromisoformat(previous["started"])
                        if delta.total_seconds() <= 300:
                            add(row, stage + ".repeat", "PrivacyEntry.swift", (
                                "Repeated settings visits without an observed grant. Check the permission handoff.",
                                "retryAccess" if stage == "accessibility" else None, "medium", previous["id"]))
                    pending[stage] = row
            if "accessibility" in checks and "setup" not in checks:
                permissions = None
        if row["outcome"] not in {"failed", "interrupted", "degraded", "committed", "recovered"}:
            continue
        totals[feature, row.get("build")] += 1
        if row["outcome"] in {"failed", "degraded", "interrupted"}:
            signal, source = finding(row)
            if signal == "paste.copied":
                source = "Inserter.swift"
            if signal in {"paste.appChanged", "paste.appUnknown", "paste.permissionMissing", "paste.copyForLater"}:
                source = "PasteTarget.swift"
            add(row, signal, source, interpret(row, signal, permissions))
    for item in issues.values():
        item["count"] = len(item["traces"])
        item["sample"] = None if item["signal"].endswith(".repeat") else totals[item["feature"], item["build"]]
    return dict(total=len(rows), issues=sorted(issues.values(), key=lambda i: -i["count"]))


def display(report, as_json, save):
    if save:
        scenarios = sorted({i["scenario"] for i in report["issues"] if i["scenario"]})
        if scenarios:
            root = CASE_ROOT
            root.mkdir(parents=True, mode=0o700, exist_ok=True)
            with tempfile.NamedTemporaryFile(mode="w", dir=root, suffix=".json", delete=False) as f:
                json.dump(dict(caseSchema=1, scenarios=scenarios), f)
                report["fixture"] = str(Path(f.name).relative_to(Path.cwd()))
        else:
            report["fixture"] = None
    if as_json:
        print(json.dumps(report))
        return
    print("Matched", report["total"], "traces,", len(report["issues"]), "findings")
    for issue in report["issues"]:
        count = str(issue["count"]) + ("/" + str(issue["sample"]) if issue["sample"] else " repeats")
        print(issue["feature"], issue["signal"], count, issue["confidence"], "confidence")
        print(" ", issue["assessment"])
        print("  Inspect", issue["inspect"], "trace", issue["traces"][-1], *issue["evidence"][-1:])
        print(" ", issue["expected"] or "No synthetic scenario available.")
        if "replay" in issue:
            replay = issue["replay"]
            print("  With matching capture: just replay", replay["id"], "CAPTURE.json",
                  "--attempt", replay["attempt"], "--expect", replay["expect"])
    if save:
        if report["fixture"]:
            print("just eval-cases", report["fixture"])
        else:
            print("No cases generated.")


def run(path):
    if not path.is_file() or path.stat().st_size > 4096:
        raise ValueError("Expected a small case file")
    data = json.loads(path.read_bytes())
    scenarios = data["scenarios"]
    if not (set(data) == {"caseSchema", "scenarios"} and data["caseSchema"] == 1
            and isinstance(scenarios, list) and 0 < len(scenarios) <= len(CASES)
            and all(isinstance(s, str) and s in CASES for s in scenarios)
            and len(set(scenarios)) == len(scenarios)):
        raise ValueError("Invalid synthetic case selection")
    result = subprocess.run(["just", "test", "--filter", "DiagnosticScenarioTests"],
                            env=dict(os.environ, MORSE_DIAGNOSTIC_CASES=json.dumps(scenarios)),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    ran = [s for s in scenarios if "MORSE_CASE_RAN=" + s in result.stdout.splitlines()]
    passed = not result.returncode and ran == scenarios
    if not passed:
        print(result.stdout, file=sys.stderr)
    print(json.dumps(dict(passed=passed, ran=ran, requested=scenarios)))
    if not passed:
        raise SystemExit(1)
