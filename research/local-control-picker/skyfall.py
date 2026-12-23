"""Skyfall's own pipeline (router, decide, shuffled re-check, verify; prompts copied from its source,
660335c) on Morse's 127 control-picking requests. Nothing is pressed."""
import json, math, re, statistics, sys, time, random
import litert_lm as L

model, data, out = sys.argv[1:4]
AX = {"button": "AXButton", "text field": "AXTextField", "text area": "AXTextArea", "checkbox": "AXCheckBox",
      "radio button": "AXRadioButton", "pop-up button": "AXPopUpButton", "link": "AXLink", "menu button": "AXMenuButton",
      "slider": "AXSlider", "search field": "AXTextField", "tab": "AXRadioButton", "switch": "AXCheckBox"}
IDS = [chr(c) for c in range(65, 91)] + [chr(c) for c in range(97, 123) if chr(c) != "n"]
ROUTES = [("c", "click"), ("p", "press"), ("y", "type"), ("s", "scroll"), ("o", "open"), ("a", "answer"), ("d", "decline"), ("k", "ask")]
ROUTE_TEXT = ("Routes: click = point at an element on the screen; press = a keyboard key or shortcut (cmd+l focuses a browser's address or search field); type = write text into a field; scroll = scroll the page up or down; open = open an app, or switch to an app the request implies (a 'show me the X' or 'show the X' request asks about something on the screen, not for an app); answer = answer a question about what is on the screen; decline = the screen cannot fulfil it; ask = unclear, ask the user.\n")

def lines(els): return "\n".join(f'{IDS[i]} {r} "{l}"' for i, (r, l) in enumerate(els))
def decide_prefix(els):
    return ('<|turn>system\nYou pick the UI element for the next step of a task. Elements of the frontmost screen, one per line as id role "label":\n'
            f"{lines(els)}\nIf no listed element fits the task, answer none.\nReply with only the element id (a single letter), or none.<turn|>\n<|turn>user\n")
def suffix(task): return f"{task}<turn|>\n<|turn>model\n"
def verify_suffix(task, l, r):
    return (f'{task}\n\nThe assistant proposes to click the element labelled "{l}" ({r}). Does clicking that element perform the request? '
            "Answer with one word: yes or no.<turn|>\n<|turn>model\n")
def summary(els):
    got, chars = [], 0
    for r, l in els[:48]:
        s = f'{r} "{l[:60]}"' if l else r
        chars += len(s) + 2
        if chars > 1400: break
        got.append(s)
    return "; ".join(got)
def router_prefix(app, els):
    t = "<|turn>system\nYou route one request to the Skyfall action that fulfils it.\n" + f"Frontmost app: {app}\n"
    t += f"Screen: {summary(els)}\n" + ROUTE_TEXT
    return t + "Answer with exactly one of the letters: " + ", ".join(f"{a} = {b}" for a, b in ROUTES) + ".\n<turn|>\n"

def by_name(say, controls):
    w = lambda t: re.findall(r"[^\W_]+", t.lower())
    a = w(say)
    if not a or a[0] not in ("click", "press", "hit", "tap", "open"): return None
    a = a[1:]
    if a[:1] == ["the"]: a = a[1:]
    if a and a[-1] in ("button", "link", "tab"): a = a[:-1]
    f = [i for i, c in enumerate(controls) if w(c.get("label") or "") == a]
    return f[0] + 1 if len(f) == 1 else None

started = time.time()
engine = L.Engine(model, backend=L.Backend.NPU, vision_backend=L.Backend.GPU, audio_backend=L.Backend.CPU, max_num_tokens=4096)
print(f"opened in {time.time() - started:.1f} s", flush=True)
def base(prefix):
    s = engine.create_session(apply_prompt_template=False, max_output_tokens=1, sampler_config=L.SamplerConfig(top_k=1, temperature=0.0))
    s.run_prefill([prefix]); return s
def score(b, text, targets):
    s = b.clone(); s.run_prefill([text])
    sc = list(s.run_text_scoring(targets).scores); s.close()
    top = max(sc); e = [math.exp(x - top) for x in sc]; t = sum(e); p = [x / t for x in e]
    i = p.index(max(p)); return i, p[i], p
ms = lambda t: (time.perf_counter() - t) * 1000

rows = []
for screen in json.load(open(data))["screens"]:
    els = [(AX[c["role"]], c.get("label") or "") for c in screen["controls"]]
    order = list(range(len(els))); random.Random(7).shuffle(order)
    for case in screen["cases"]:
        say = case["say"]; r = dict(split=screen["split"], screen=screen["id"], kind=case["kind"], say=say, expect=case["expect"])
        t = time.perf_counter(); b = base(router_prefix(screen["app"], els)); i, p, _ = score(b, suffix(say), [a for a, _ in ROUTES]); b.close()
        r["route"], r["route_p"], r["route_ms"] = ROUTES[i][1], p, ms(t)
        t = time.perf_counter(); b = base(decide_prefix(els)); i, p, _ = score(b, suffix(say), IDS[:len(els)] + ["none"])
        r["pick"], r["pick_p"], r["decide_ms"] = (i + 1 if i < len(els) else None), p, ms(t)
        t = time.perf_counter(); r["yes"] = None
        if r["pick"]:
            ro, la = els[r["pick"] - 1]; r["yes"] = score(b, verify_suffix(say, la, ro), ["yes", "no"])[2][0]
        r["verify_ms"] = ms(t); b.close()
        t = time.perf_counter(); b = base(decide_prefix([els[j] for j in order])); i, p, _ = score(b, suffix(say), IDS[:len(els)] + ["none"]); b.close()
        r["again"], r["again_p"], r["again_ms"] = (order[i] + 1 if i < len(els) else None), p, ms(t)
        r["name"] = by_name(say, screen["controls"]); rows.append(r)
json.dump(rows, open(out, "w"), indent=1)
