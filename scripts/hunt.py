"""Run Morse's native interaction checks or inspect an existing snapshot folder."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

WINDOWS = (
    "main menu ready", "closed to menu bar", "reopened main menu ready",
    "popover opened fits", "popover header shown fits", "popover row added, header gone fits",
    "Copy dismissed popover", "Return dismissed popover", "⌘C second row dismissed popover",
    "Open Morse dismissed popover",
)
FRAMES = (
    "dictation-exit", "dictation-private", "dictation-draft",
    "chat-wrapped", "chat-unbroken", "chat-scroll", "chat-short",
)


def inspect_run(suite, folder):
    problems = []
    if suite == "windows":
        trace = folder / "window-trace.txt"
        if not trace.is_file():
            return ["missing window-trace.txt"]
        try:
            lines = trace.read_text(encoding="utf-8").splitlines()
        except UnicodeDecodeError:
            return ["invalid window-trace.txt encoding"]
        for line in lines:
            if "FAILED" in line or line.startswith("no "):
                problems.append(line)
        expected = WINDOWS + tuple(f"{section} same window" for section in
                                   "providers speech cleanup assistant local shortcuts updates".split())
        for step in expected:
            if not any(line == step or line.startswith(step + " ") for line in lines):
                problems.append("missing pass: " + step)
        frames = ["popover-shrunk.png"]
    else:
        frames = [f"pill-{name}{look}.png" for name in FRAMES for look in ("", "-dark")]
        log = folder / "run.log"
        if not log.is_file():
            problems.append("missing run.log (screenshots alone cannot verify actions)")
        else:
            lines = log.read_text(errors="replace").splitlines()
            problems.extend(line for line in lines if "snapshot failed for " in line)
            if not any(line.startswith("snapshots: ") and "images in " in line for line in lines):
                problems.append("missing snapshot completion")
    for name in frames:
        path = folder / name
        data = path.read_bytes() if path.is_file() else b""
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xaeB`\x82"):
            problems.append("missing or incomplete image: " + name)
    return problems


def run(suite, folder):
    folder.mkdir()
    if subprocess.run(["pgrep", "-x", "Morse Dev"], stdout=subprocess.DEVNULL).returncode != 1:
        return ["blocked: Morse Dev may be running, left it alone"]
    command = ["just", "snapshots", str(folder), "--here", "--no-wait",
               "MORSE_HUNT=1", f"MORSE_SNAPSHOT_{suite.upper()}=1"]
    with (folder / "run.log").open("w") as log:
        status = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT).returncode
    if status and "hunt: Morse Dev is already running" in (folder / "run.log").read_text(errors="replace"):
        return ["blocked: Morse Dev started during the build, left it alone"]
    problems = inspect_run(suite, folder)
    if status:
        problems.insert(0, f"snapshot command exited {status}, see run.log")
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=["windows", "composer", "all"], default="all", nargs="?")
    parser.add_argument("--inspect", type=Path, help="read one existing suite folder without launching Morse")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    if args.inspect and args.suite == "all":
        parser.error("choose windows or composer for --inspect")
    if not args.inspect:
        root = Path(".context/hunts")
        root.mkdir(parents=True, exist_ok=True)
        root = Path(tempfile.mkdtemp(dir=root)).resolve()
    results = []
    for suite in (["windows", "composer"] if args.suite == "all" else [args.suite]):
        folder = args.inspect or root / suite
        problems = inspect_run(suite, folder) if args.inspect else run(suite, folder)
        state = "pass" if not problems else "fail"
        if problems and problems[0].startswith("blocked:"):
            state = "blocked"
        results.append(dict(suite=suite, folder=str(folder), status=state, problems=problems))
    report = dict(mode="inspect" if args.inspect else "live", results=results)
    if not args.inspect:
        report["commit"] = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
        report["dirty"] = bool(subprocess.check_output(["git", "status", "--porcelain"]))
        (root / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    if args.json:
        print(json.dumps(report, ensure_ascii=False))
    else:
        for result in results:
            print(result["status"].upper(), result["suite"], result["folder"])
            for problem in result["problems"]:
                print("  " + problem)
    return int(any(result["status"] != "pass" for result in results))


if __name__ == "__main__":
    raise SystemExit(main())
