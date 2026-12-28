import json
import re
import sys
from pathlib import Path

path, task, status = sys.argv[1:]
log = re.sub(r"\x1b\[[0-9;]*m", "", Path(path).read_text(errors="replace"))
# Parameterized probes in the frozen suites, plus one ordinary proseUnchanged test.
expected = {
    "t1": {"terminal": 9, "otherCodePlaces": 2, "moneyStaysMoney": 8},
    "t2": {"terminal": 8, "otherCodePlaces": 2, "proseInCodePlaces": 5},
}[task]
total = sum(expected.values()) + 1


def reject(reason):
    sys.exit(f"{path}: can't score this run ({reason})")


# The pinned regression suites contain 7 and 10 tests. Swift counts each
# parameterized function once in the summary, regardless of its case count.
summaries = re.findall(r"^.*?(Test run with \d+ tests? in \d+ suites? .*?)$", log, re.M)
if len(summaries) != 1:
    reject("expected one completed run")
summary = summaries[0]
outcome = re.fullmatch(r"Test run with 21 tests in 3 suites (passed|failed) after [\d.]+ seconds?(?: with (\d+) issues?)?\.?", summary)
if not outcome or status != ("0" if outcome[1] == "passed" else "1"):
    reject("unexpected summary or test exit status")

cases = {name: set() for name in expected}
completed = {}
hidden, regress = set(), set()
issues = 0
for line in log.splitlines():
    case = re.search(r"Passing \d+ arguments? (.+) to (\w+)\(", line)
    if case and case[2] in cases:
        if case[1] in cases[case[2]]:
            reject("duplicate probe case")
        cases[case[2]].add(case[1])
    end = re.search(r"Test (\w+)\([^)]*\) (passed|failed) after ", line)
    if end and (end[1] in expected or end[1] == "proseUnchanged"):
        if end[1] in completed:
            reject("duplicate probe result")
        completed[end[1]] = end[2]
    if "recorded an issue" not in line:
        continue
    issue = re.search(r'✘ Test (.+?) recorded an issue(?: with \d+ arguments? (.+?))? at (Hidden|CodeRulesTests|CodeWordsTests)\.swift:\d+', line)
    if not issue:
        reject("unrecognized issue")
    issues += 1
    name, args, source = issue.groups()
    name = name.split("(")[0]
    if source == "Hidden":
        if not (name == "proseUnchanged" and args is None) and args not in cases.get(name, set()):
            reject("unknown probe failure")
        hidden.add((name, args or ""))
    else:
        regress.add((name, args or ""))

if issues != int(outcome[2] or 0) or bool(issues) != (outcome[1] == "failed"):
    reject("issue count disagrees with summary")
if {name: len(values) for name, values in cases.items()} != expected:
    reject("incomplete probe cases")
failed = {name for name, _ in hidden}
for name in [*expected, "proseUnchanged"]:
    if completed.get(name) != ("failed" if name in failed else "passed"):
        reject(f"missing or inconsistent result for {name}")

print(json.dumps({"builds": True, "hidden_total": total, "hidden_failed": len(hidden),
    "hidden_pass_pct": round(100 * (total - len(hidden)) / total, 1), "regressions": len(regress),
    "hidden_failures": sorted(" ".join(x) for x in hidden), "regression_failures": sorted(" ".join(x) for x in regress),
    "summary": summary}, indent=1))
