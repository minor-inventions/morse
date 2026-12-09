"""Tables from bench_brain.py / bench_cloud.py results.

    python3 summarize.py results/qwen3.5-4b.jsonl [more.jsonl ...]

Per file and mode: how often the brain did what the request wanted, how often it did something
acceptable, the dangerous error (acting when the user didn't ask it to), pointing and drawing
recall, prompt size, and the median time to the first speakable word.
"""
import json, os, statistics, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from judge import judge  # noqa: E402


def med(xs):
    xs = [x for x in xs if x is not None]
    return round(statistics.median(xs)) if xs else None


def p90(xs):
    xs = sorted(x for x in xs if x is not None)
    return xs[int(len(xs) * 0.9)] if xs else None


for path in sys.argv[1:]:
    rows = [json.loads(line) for line in open(path)]
    # Local rows are judged again from their text, so a fix to judge.py applies to old runs.
    for r in rows:
        if "prompt_tokens" in r:
            r["did"] = judge(r["mode"], r["text"])
    print(f"\n## {path}\n")
    print("| Shape | Did what was wanted | Acceptable | Acted unasked | Missed an action | Pointed when wanted | Drew when wanted | Prompt tokens (median) | First token, ms | First speech, ms (median / p90) | No speech before acting |")
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    for mode in ["tags", "registry", "routed", "tools", "router"]:
        rs = [r for r in rows if r["mode"] == mode]
        if not rs:
            continue
        n = len(rs)
        want = sum(r["did"] == r["want"] for r in rs)
        ok = sum(r["did"] in r["ok"] for r in rs)
        unasked = sum(r["did"].startswith("act") and "act" not in r["ok"] for r in rs)
        missed = sum(r["want"] == "act" and not r["did"].startswith("act") for r in rs)
        point = [r for r in rs if r["want"] == "point"]
        board = [r for r in rs if r["want"] == "board"]
        silent = [r for r in rs if r.get("called") and r.get("spoke_first") is False]
        called = [r for r in rs if r.get("called")]
        tokens = med([r.get("prompt_tokens") or r.get("tokens_in") for r in rs])
        speech = [r["first_speech"] for r in rs] if mode != "router" else []
        print(f"| {mode} | {want}/{n} | {ok}/{n} | {unasked} | {missed} | "
              f"{sum(r['did'] == 'point' for r in point)}/{len(point)} | {sum(r['did'] == 'board' for r in board)}/{len(board)} | "
              f"{tokens} | {med([r.get('first_token') or r.get('first_event') for r in rs])} | "
              f"{med(speech) if speech else '–'} / {p90(speech) if speech else '–'} | "
              f"{f'{len(silent)}/{len(called)}' if mode == 'tools' else '–'} |")
    # Router confusions, and the acts the brain did unasked.
    for mode in ["tags", "registry", "routed", "tools", "router"]:
        bad = [r for r in rows if r["mode"] == mode and r["did"] not in r["ok"]]
        if bad:
            print(f"\n{mode}, not acceptable ({len(bad)}): " + "; ".join(f"#{r['id']} {r['want']}→{r['did']}" for r in bad))
