import json
import subprocess
import sys
import tempfile
from pathlib import Path

parser = Path(__file__).resolve().parents[1] / "harness/parse.py"


def run(lines, status, task="t1", valid=False):
    with tempfile.NamedTemporaryFile(mode="w") as log:
        log.write("\n".join(lines))
        log.flush()
        result = subprocess.run([sys.executable, "-I", parser, log.name, task, str(status)],
                                capture_output=True, text=True)
    if valid:
        assert result.returncode == 0, result.stderr
        return json.loads(result.stdout)
    assert result.returncode != 0 and not result.stdout, result.stdout


for task, terminal, third, count in [("t2", 8, "proseInCodePlaces", 5), ("t1", 9, "moneyStaysMoney", 8)]:
    probes = []
    for name, n in [("terminal", terminal), ("otherCodePlaces", 2), (third, count), ("proseUnchanged", 0)]:
        probes.extend(f"◇ Passing 1 argument value → {i} to {name}(value:)" for i in range(n))
        probes.append(f"✔ Test {name}() passed after 0.001 seconds.")
    passed = "✔ Test run with 21 tests in 3 suites passed after 0.002 seconds."
    assert run(probes + [passed], 0, task, True)["hidden_pass_pct"] == 100
    run(probes[1:] + [passed], 0, task)
    run(probes[:-1] + [passed], 0, task)
    run(probes + [passed], 1, task)
    run([passed], 0, task)

failed = "✘ Test run with 21 tests in 3 suites failed after 0.002 seconds with 1 issue."
regression = '✘ Test "Rule ids are unique" recorded an issue at CodeRulesTests.swift:12:3'
score = run(probes + [regression, failed], 1, valid=True)
assert score["regressions"] == 1 and score["hidden_pass_pct"] == 100
run(probes + [failed], 1)
run(probes + [regression, failed], 0)
run(probes + [regression, regression, failed], 1)
run(probes + ["✘ Test unknown recorded an issue somewhere", failed], 1)
issue = "✘ Test terminal(value:) recorded an issue with 1 argument value → 0 at Hidden.swift:14:3"
bad = [line.replace("terminal() passed", "terminal() failed") for line in probes]
assert run(bad + [issue, failed], 1, valid=True)["hidden_pass_pct"] == 95
