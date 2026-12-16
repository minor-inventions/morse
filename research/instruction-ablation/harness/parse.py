import json, re, sys
log = re.sub(r"\x1b\[[0-9;]*m", "", open(sys.argv[1], errors="replace").read())
total = {"t1": 20, "t2": 16}[sys.argv[2]]
hidden, regress = set(), set()
for m in re.finditer(r'✘ Test (\S+?)\(.*? recorded an issue(?: with \d+ arguments? (.*?))? at (\w+)\.swift:\d+', log):
    (hidden if m.group(3) == "Hidden" else regress).add((m.group(1), m.group(2) or ""))
summary = re.search(r'Test run with \d+ tests? in \d+ suites? (passed|failed)[^\n]*', log)
if not summary:
    sys.exit(f"{sys.argv[1]}: the test run didn't finish, so it can't be scored")
print(json.dumps({"builds": True, "hidden_total": total, "hidden_failed": len(hidden),
    "hidden_pass_pct": round(100 * (total - len(hidden)) / total, 1), "regressions": len(regress),
    "hidden_failures": sorted(" ".join(x) for x in hidden), "regression_failures": sorted(" ".join(x) for x in regress),
    "summary": summary.group(0) if summary else None}, indent=1))
