"""Skyfall's own pipeline (router, decide, shuffled re-check, verify; prompts copied from its source,
660335c) on Morse's 127 control-picking requests. Nothing is pressed."""
import json, math, re, statistics, sys, time, random
import litert_lm as L

model, data, out = sys.argv[1:4]  # and a cache folder
AX = {"button": "AXButton", "text field": "AXTextField", "text area": "AXTextArea", "checkbox": "AXCheckBox",
      "radio button": "AXRadioButton", "pop-up button": "AXPopUpButton", "link": "AXLink", "menu button": "AXMenuButton",
      "slider": "AXSlider", "search field": "AXTextField", "tab": "AXRadioButton", "switch": "AXCheckBox", "combo box": "AXComboBox",
      "menu item": "AXMenuItem", "stepper": "AXIncrementor", "disclosure triangle": "AXDisclosureTriangle"}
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

# A screen of more than 51 is ranked for the request, as in Skyfall's ScreenCandidates.swift.
SYNONYMS = [
    ["sign", "log", "login", "logout", "signin", "signout"],
    ["out", "off", "logout", "signout"],
    ["delete", "remove", "trash", "discard", "erase", "bin"],
    ["settings", "preferences", "options", "configuration"],
    ["search", "find", "lookup"],
    ["send", "submit"],
    ["new", "create", "add", "compose"],
    ["close", "dismiss"],
    ["edit", "modify", "change", "rename"],
    ["photo", "picture", "image"],
    ["mail", "email", "message", "messages"],
    ["reload", "refresh"],
    ["buy", "purchase", "checkout", "order"],
    ["cart", "basket", "bag"],
    ["next", "continue", "proceed", "forward"],
    ["previous", "back"],
    ["ok", "accept", "agree", "allow", "confirm"],
    ["cancel", "decline", "reject", "deny"],
    ["profile", "account"],
    ["download", "downloads", "save"],
    ["play", "resume"],
    ["pause", "stop"],
    ["favorite", "favourite", "star", "like", "bookmark"],
    ["help", "support"],
    ["share", "export"],
]
STOP = set("the a an my button link field tab to of in on for and it me this that with is at please click press tap".split())
words = lambda t: re.findall(r"[^\W_]+", t.lower())
groups = lambda w: {i for i, g in enumerate(SYNONYMS) if w in g}
def label_score(label, task):
    n = 0
    for w in set(words(label)) - STOP:
        if w in task: n += 10
        elif groups(w) and any(groups(t) & groups(w) for t in task): n += 6
        elif len(w) >= 4 and any(len(t) >= 4 and (t.startswith(w) or w.startswith(t)) for t in task): n += 3
    return n
def ranked(els, say):
    if len(els) <= 51: return list(range(len(els)))
    task = set(words(say)) - STOP
    return sorted(range(len(els)), key=lambda i: (-label_score(els[i][1], task) - (2 if els[i][0] in ("AXTextField", "AXTextArea") else 0), i))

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
engine = L.Engine(model, backend=L.Backend.NPU, max_num_tokens=4096, cache_dir=sys.argv[4])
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

def pick(els, say):
    """Decide, decide again shuffled, then verify."""
    r = {}; t = time.perf_counter(); b = base(decide_prefix(els)); i, p, _ = score(b, suffix(say), IDS[:len(els)] + ["none"])
    r["pick"], r["pick_p"], r["decide_ms"] = (i if i < len(els) else None), p, ms(t)
    t = time.perf_counter(); r["yes"] = None
    if r["pick"] is not None:
        ro, la = els[r["pick"]]; r["yes"] = score(b, verify_suffix(say, la, ro), ["yes", "no"])[2][0]
    r["verify_ms"] = ms(t); b.close()
    order = list(range(len(els))); random.Random(7).shuffle(order)
    t = time.perf_counter(); b = base(decide_prefix([els[j] for j in order])); i, p, _ = score(b, suffix(say), IDS[:len(els)] + ["none"]); b.close()
    r["again"], r["again_p"], r["again_ms"] = (order[i] if i < len(els) else None), p, ms(t)
    return r

rows = []
for screen in json.load(open(data))["screens"]:
    every = [(AX[c["role"]], c.get("label") or "") for c in screen["controls"]]
    for case in screen["cases"]:
        say = case["say"]; order = ranked(every, say); top = order[:51]; els = [every[i] for i in top]
        number = lambda where, i: None if i is None else where[i] + 1
        r = dict(split=screen["split"], screen=screen["id"], kind=case["kind"], say=say, expect=case["expect"],
                 ok=([case["expect"]] if case["expect"] else []) + case.get("also", []), controls=len(every))
        t = time.perf_counter(); b = base(router_prefix(screen["app"], els)); i, p, _ = score(b, suffix(say), [a for a, _ in ROUTES]); b.close()
        r["route"], r["route_p"], r["route_ms"] = ROUTES[i][1], p, ms(t)
        got = pick(els, say); got["pick"], got["again"] = number(top, got["pick"]), number(top, got["again"]); r |= got
        # After a miss, up to three more screens of 51; one found there must pass every check.
        r["more"], r["more_ms"] = None, 0; t = time.perf_counter()
        if r["route"] == "click" and (r["pick"] is None or r["pick_p"] < 0.5):
            for n in (1, 2, 3):
                where = order[51 * n:51 * (n + 1)]
                if not where: break
                g = pick([every[i] for i in where], say)
                if g["pick"] is not None and g["pick_p"] >= 0.8 and g["again"] == g["pick"] and g["again_p"] >= 0.5 and g["yes"] >= 0.5:
                    r["more"] = number(where, g["pick"]); break
            r["more_ms"] = ms(t)
        r["name"] = by_name(say, screen["controls"]); rows.append(r)
    print(screen["id"], len(rows), flush=True)
json.dump(rows, open(out, "w"), indent=1)
