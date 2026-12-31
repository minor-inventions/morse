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
SECTIONS = "providers speech cleanup search local shortcuts updates".split()


def inspect_run(folder):
    trace = folder / "window-trace.txt"
    if not trace.is_file():
        return ["missing window-trace.txt"]
    try:
        lines = trace.read_text(encoding="utf-8").splitlines()
    except UnicodeDecodeError:
        return ["invalid window-trace.txt encoding"]
    problems = [line for line in lines if "FAILED" in line or line.startswith("no ")]
    expected = WINDOWS + tuple(f"{section} same window" for section in SECTIONS)
    for step in expected:
        if not any(line == step or line.startswith(step + " ") for line in lines):
            problems.append("missing pass: " + step)
    image = folder / "popover-shrunk.png"
    data = image.read_bytes() if image.is_file() else b""
    if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xaeB`\x82"):
        problems.append("missing or incomplete image: " + image.name)
    return problems


def run(folder):
    folder.mkdir()
    if subprocess.run(["pgrep", "-x", "Morse Dev"], stdout=subprocess.DEVNULL).returncode != 1:
        return ["blocked: Morse Dev may be running, left it alone"]
    command = ["just", "snapshots", str(folder), "--here", "--no-wait",
               "MORSE_HUNT=1", "MORSE_SNAPSHOT_WINDOWS=1"]
    with (folder / "run.log").open("w") as log:
        status = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT).returncode
    if status and "hunt: Morse Dev is already running" in (folder / "run.log").read_text(errors="replace"):
        return ["blocked: Morse Dev started during the build, left it alone"]
    problems = inspect_run(folder)
    if status:
        problems.insert(0, f"snapshot command exited {status}, see run.log")
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=["windows"], default="windows", nargs="?")
    parser.add_argument("--inspect", type=Path, help="read one existing suite folder without launching Morse")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    if not args.inspect:
        root = Path(".context/hunts")
        root.mkdir(parents=True, exist_ok=True)
        root = Path(tempfile.mkdtemp(dir=root)).resolve()
    folder = args.inspect or root / args.suite
    problems = inspect_run(folder) if args.inspect else run(folder)
    state = "pass" if not problems else "blocked" if problems[0].startswith("blocked:") else "fail"
    results = [dict(suite=args.suite, folder=str(folder), status=state, problems=problems)]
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
