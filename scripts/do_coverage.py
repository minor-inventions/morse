"""Check the named Do it regressions in the existing Swift Testing run."""
from pathlib import Path
import json
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
AREAS = {"direct", "routing", "workflows", "interruptions", "screen", "verification"}


def cases(groups):
    if set(groups) != AREAS or any(not isinstance(v, list) or len(v) < 4 for v in groups.values()):
        raise ValueError("Expected at least four cases in each Do it area")
    names = [case for group in groups.values() for case in group]
    if len(names) != len(set(names)) or not all(re.fullmatch(r"\w+Tests\.\w+", n) for n in names):
        raise ValueError("Each case needs a unique SuiteTests.method")
    return names


def passed(path):
    swift = path.with_name(path.stem + "-swift-testing.xml")
    found, failed = set(), set()
    for test in ET.parse(swift if swift.exists() else path).iter("testcase"):
        suite = test.get("classname", "").split(".")[-1]
        case = suite + "." + test.get("name", "").split("(")[0]
        found.add(case)
        if any(test.find(tag) is not None for tag in ("skipped", "failure", "error")):
            failed.add(case)
    return found - failed


def main():
    groups = json.loads((ROOT / "evals/do/coverage.json").read_text())
    names = cases(groups)
    with tempfile.TemporaryDirectory() as folder:
        if len(sys.argv) == 2:
            path = Path(sys.argv[1])
        else:
            path = Path(folder) / "do.xml"
            suites = sorted({name.split(".")[0] for name in names})
            subprocess.run(["just", "test", "--filter", r"\.(" + "|".join(suites) + ")/",
                            "--xunit-output", str(path)], cwd=ROOT, check=True)
        ok = passed(path)
    for area, group in groups.items():
        print(f"{area}: {len(ok.intersection(group))}/{len(group)} scripted checks")
    missing = sorted(set(names) - ok)
    if missing:
        sys.exit("Missing or unsuccessful: " + ", ".join(missing))


if __name__ == "__main__":
    main()
