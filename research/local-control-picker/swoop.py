"""Swooplet-Omni-2B on Morse's control-picking requests, with its own prompt. Nothing is pressed."""
import json, math, re, statistics as st, sys, time, urllib.request
from collections import Counter
HEAD = "<|im_start|>system\nYou control the computer. Answer only with actions.<|im_end|>\n<|im_start|>user\n"
ANSWER = "<|im_end|>\n<|im_start|>assistant\n<think></think>"
ROLE = {"text field": "field", "text area": "field", "search field": "field", "combo box": "field", "pop-up button": "button",
        "menu button": "button", "radio button": "button", "switch": "checkbox"}
def post(prompt, n):
    body = json.dumps(dict(prompt=prompt, temperature=0, n_predict=n, cache_prompt=True, n_probs=1)).encode()
    return json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8091/completion", body, {"Content-Type": "application/json"}), timeout=120))
def row(i, c):
    return " ".join(x for x in (f"{i:03}", ROLE.get(c["role"], c["role"]), (c.get("label") or "")[:80], (c.get("value") or "")[:40]) if x).replace("<", "(").replace("\n", " ")
rows = []
for screen in json.load(open(sys.argv[1]))["screens"]:
    start = HEAD + "On screen:\n" + "\n".join(row(i, c) for i, c in enumerate(screen["controls"], 1)) + "\n\nThe person said:"
    t = time.perf_counter(); post(start, 0); read = (time.perf_counter() - t) * 1000
    for case in screen["cases"]:
        t = time.perf_counter(); r = post(start + " " + case["say"] + ANSWER, 40); ms = (time.perf_counter() - t) * 1000
        said = r["content"].strip(); lines = said.split("\n")
        m = re.fullmatch(r"(click|double|right|set) (\d{3})\b.*", lines[0])
        p = math.exp(sum(x.get("logprob", 0) for x in r.get("completion_probabilities", [])))
        rows.append(dict(screen=screen["id"], kind=case["kind"], say=case["say"], ok=([case["expect"]] if case.get("expect") else []) + case.get("also", []),
                         said=said, pick=int(m[2]) if m else None, steps=len(lines), p=p, ms=ms, read=read, controls=len(screen["controls"])))
json.dump(rows, open(sys.argv[2], "w"), indent=0)
good = lambda v, r: v in r["ok"] if v else not r["ok"]
def show(name, f):
    can = [r for r in rows if r["ok"]]; act = [r for r in rows if f(r)]; k = Counter(r["kind"] for r in rows if good(f(r), r)); a = Counter(r["kind"] for r in rows)
    print(f"{name:26} right {sum(good(f(r), r) for r in can)}/{len(can)}  wrong {sum(not good(f(r), r) for r in act)}/{len(act)}  " + ", ".join(f"{x} {k[x]}/{a[x]}" for x in a))
show("first line", lambda r: r["pick"]); one = lambda r: r["pick"] if r["steps"] == 1 else None
show("only when one step", one)
for t in (.5, .7, .8, .9, .95, .99): show(f"one step, sure {t}", lambda r: one(r) if r["p"] >= t else None)
v = sorted(r["ms"] for r in rows); q = sorted({(r["screen"], r["read"]) for r in rows}, key=lambda x: x[1]); print(f"answer {st.median(v):.0f} / {v[int(len(v)*.95)]:.0f} ms; list read {st.median(x[1] for x in q):.0f} ms, longest {q[-1][1]:.0f}")
print("no press said:", Counter(r["said"].split()[0] if r["said"] else "" for r in rows if not r["pick"]).most_common(12))
print("WRONG one step:", *[f"\n [{r['kind']}] {r['screen']}: {r['say']} -> {r['said']!r} want {r['ok']} p {r['p']:.2f}" for r in rows if one(r) and not good(one(r), r)][:60])
