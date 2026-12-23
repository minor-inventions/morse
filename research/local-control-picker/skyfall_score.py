import json, statistics as st, sys
from collections import Counter
R = json.load(open(sys.argv[1])); T = float(sys.argv[2]) if len(sys.argv) > 2 else 0.5
d = lambda r: r["pick"] if r["pick"] and r["pick_p"] >= T else None
good = lambda v, r: v in r["ok"] if v else not r["ok"]
sure = lambda r: r["pick"] and d(r) if click(r) and d(r) else (r["more"] if click(r) else None)
two = lambda r: d(r) if d(r) and r["again"] == r["pick"] and r["again_p"] >= T else None
yes = lambda v, r: v if v and r["yes"] >= T else None
click = lambda r: r["route"] == "click" and r["route_p"] >= 0.8
def pipe(r):  # As Skyfall runs it: a sure click route needs the re-check; an unsure route also needs the yes.
    if click(r): return two(r) or (r["more"] if not d(r) else None)
    return yes(two(r), r) if r["route_p"] < 0.8 else None
ways = {"name rule": lambda r: r["name"], "decide only": d, "router + decide": sure,
        "Skyfall's full order": pipe, "full + verify always": lambda r: yes(pipe(r), r),
        "no router: twice + verify": lambda r: yes(two(r), r),
        "name, then router + decide": lambda r: r["name"] or sure(r), "name, then full": lambda r: r["name"] or pipe(r), "name, then full + verify": lambda r: r["name"] or yes(pipe(r), r)}
for n, f in ways.items():
    can = [r for r in R if r["ok"]]; act = [r for r in R if f(r)]
    k = Counter(r["kind"] for r in R if good(f(r), r)); a = Counter(r["kind"] for r in R)
    print(f"{n:27} right {sum(good(f(r), r) for r in can)}/{len(can)}  wrong {sum(not good(f(r), r) for r in act)}/{len(act)}  " + ", ".join(f"{x} {k[x]}/{a[x]}" for x in a))
print("routes:", {k: dict(Counter(r["route"] for r in R if r["kind"] == k)) for k in {r["kind"] for r in R}})
q = lambda v: f"{st.median(v):.0f} / {sorted(v)[int(len(v) * .95)]:.0f} ms"
for k in ("route_ms", "decide_ms", "again_ms", "verify_ms"): print(k, q([r[k] for r in R]))
print("route+decide", q([r["route_ms"] + r["decide_ms"] + r["more_ms"] for r in R]), "| + again", q([r["route_ms"] + r["decide_ms"] + r["again_ms"] for r in R]), "| + verify", q([r["route_ms"] + r["decide_ms"] + r["again_ms"] + r["verify_ms"] for r in R]))
print("WRONG with full:", *[f"\n  [{r['kind']}] {r['say']} -> #{pipe(r)} want {r['expect']} (p {r['pick_p']:.2f}, yes {r['yes']:.2f})" for r in R if pipe(r) and not good(pipe(r), r)])
print("WRONG when sure:", *[f"\n  [{r['kind']}] {r['screen']}: {r['say']} -> #{sure(r)} want {r['ok']}" for r in R if sure(r) and not good(sure(r), r)])
for big in (False, True):
    X = [r for r in R if (r["controls"] > 51) == big and r["ok"]]
    print("over 51 controls" if big else "51 or fewer", f"{sum(good(sure(r), r) for r in X)}/{len(X)} right when sure")
