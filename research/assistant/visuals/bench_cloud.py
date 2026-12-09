"""Runs the 30 questions through cloud brains with Morse's own prompt: as a local brain gets
it (the board) and as a cloud brain gets it (the canvas, ADR 0036 and 0039). Keeps when each
piece of text arrived, like generate.py, so score.sh can score the board rows and the summary
can time the canvas.

    python3 -m venv .venv && .venv/bin/pip install anthropic openai
    .venv/bin/python -I bench_cloud.py --keychain  # Claude Haiku, Sonnet and Opus 5.5

    # ADR 0039's before and after, on the canvas prompt only, with OpenAI models too:
    .venv/bin/python -I bench_cloud.py --keychain --approach canvas --claude claude-haiku-5-5 \
        --openai gpt-6-luna --source e938bc5 --out results/cloud-rich/before

Prints what it will cost first and asks y/n; nothing is sent before a yes. It calls the
providers with the user's own keys (`--keychain`: the ones saved in Morse's Settings, read
with /usr/bin/security, which asks nothing; never printed), so it never runs in CI. The
prompt is read from Morse's source (MorseModels/Assistant.swift), so it's what the app sends.
"""
import argparse, json, os, re, subprocess, sys, time

here = os.path.dirname(os.path.abspath(__file__))
repo = os.path.abspath(os.path.join(here, "..", "..", ".."))
sys.path.insert(0, here)
from prompts import message  # noqa: E402  Morse's user message: the screen first

# Morse's own request settings per model (MorseModels/CleanupModel.swift), and list prices per
# million tokens (input, output), December 2026 (research/assistant/notes/brain.md).
CLAUDE = {
    "claude-haiku-5-5": dict(thinking="disabled", price=(0.10, 0.50)),
    "claude-sonnet-5-5": dict(thinking="between_tools", price=(2.00, 10.00)),
    "claude-opus-5-5": dict(thinking=None, price=(4.00, 20.00)),
}
OPENAI = {"gpt-6-luna": (0.10, 0.50), "gpt-6.1-terra": (1.00, 5.00)}
# Output we expect at most, per row, for the estimate: an answer, or an answer and a page.
EXPECT_OUT = {"board": 400, "canvas": 2500}
SOURCE = "Packages/MorseKit/Sources/MorseModels/Assistant.swift"


def swift_string(source, name):
    """A `static let <name> = \"\"\" ... \"\"\"` from Swift, as the app sees it."""
    m = re.search(r'static let ' + name + r' = """\n(.*?)\n\s*"""', source, re.S)
    if not m:
        return None
    lines = [line[8:] if line.startswith("        ") else line.lstrip() for line in m.group(1).split("\n")]
    text = "\n".join(lines)
    return re.sub(r"\\\n", "", text).replace("\\\\", "\\")


def prompts(ref=None):
    """Morse's prompts per approach. This checkout's come from the app's own code
    (`morse-marks --print-prompt`, built if needed), page size and all; another revision's
    (`--source`, `--compare`, for a before) are read from its Swift source."""
    if not ref:
        kit = os.path.join(repo, "Packages", "MorseKit")
        subprocess.run(["swift", "build", "--force-resolved-versions", "--product", "morse-marks"], cwd=kit,
                       check=True, capture_output=True)
        marks = os.path.join(kit, ".build", "debug", "morse-marks")
        said = lambda kind: subprocess.run([marks, "--print-prompt", kind], capture_output=True, text=True,
                                           check=True).stdout
        return {"board": said("local"), "canvas": said("cloud")}
    source = subprocess.run(["git", "-C", repo, "show", f"{ref}:{SOURCE}"], capture_output=True, text=True,
                            check=True).stdout
    core = swift_string(source, "core")
    if core:
        return {"board": core + "\n\n" + swift_string(source, "board"),
                "canvas": core + "\n\n" + swift_string(source, "canvasBrief")}
    system = swift_string(source, "system")
    return {"board": system, "canvas": system + "\n\n" + swift_string(source, "canvas")}


PROMPTS = {"board": None, "canvas": None}  # the approaches, for --approach's choices
MAX_TOKENS = {"board": 1024, "canvas": 4096}


def keychain(account):
    """A key Morse saved (Settings), read with /usr/bin/security, which asks nothing. Never printed."""
    out = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", "fyi.savi.morse.cleanup", "-a",
                          account, "-w"], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else None


def estimate(models, questions, prompt_sets):
    rows = []
    for model, price in models:
        cost = 0.0
        for approach, prompt in [pair for ps in prompt_sets for pair in ps.items()]:
            for q in questions:
                tokens_in = (len(prompt) + len(message(q))) / 3.5
                cost += tokens_in * price[0] / 1e6 + EXPECT_OUT[approach] * price[1] / 1e6
        rows.append((model, cost))
    return rows


def run_claude(model, approach, q, system):
    import anthropic

    client = anthropic.Anthropic()
    kwargs = dict(
        model=model, max_tokens=MAX_TOKENS[approach], system=system,
        messages=[{"role": "user", "content": message(q)}], output_config={"effort": "low"},
    )
    if CLAUDE[model]["thinking"]:
        kwargs["thinking"] = {"type": CLAUDE[model]["thinking"]}
    start = time.perf_counter()
    chunks = []
    with client.messages.stream(**kwargs) as stream:
        for text in stream.text_stream:
            chunks.append([round((time.perf_counter() - start) * 1000), text])
        usage = stream.get_final_message().usage
    return chunks, usage.input_tokens, usage.output_tokens


def run_openai(model, approach, q, system):
    import openai

    client = openai.OpenAI()
    start = time.perf_counter()
    chunks, usage = [], None
    stream = client.chat.completions.create(
        model=model, stream=True, stream_options={"include_usage": True}, reasoning_effort="none",
        messages=[{"role": "system", "content": system}, {"role": "user", "content": message(q)}],
    )
    for event in stream:
        if event.usage:
            usage = event.usage
        if event.choices and event.choices[0].delta.content:
            chunks.append([round((time.perf_counter() - start) * 1000), event.choices[0].delta.content])
    return chunks, usage.prompt_tokens if usage else 0, usage.completion_tokens if usage else 0


def summarize(rows):
    """Per model and approach: how often it drew what, and when."""
    out = []
    for (model, approach), group in sorted(rows.items()):
        canvas = [r for r in group if "[[canvas" in r["text"]]
        board = [r for r in group if "[[board" in r["text"]]
        first_tag, page_done = [], []
        for r in canvas:
            t, text = None, ""
            for ms, piece in r["chunks"]:
                text += piece
                if t is None and "[[canvas" in text:
                    t = ms
                if text.count("```") >= 2:
                    page_done.append(ms)
                    break
            if t is not None:
                first_tag.append(t)
        med = lambda xs: sorted(xs)[len(xs) // 2] if xs else None
        out.append(
            f"| {model} | {approach} | {len(board)} | {len(canvas)} | {med(first_tag)} | {med(page_done)} | "
            f"{sum(r['cost'] for r in group):.2f} |")
    return "\n".join(
        ["| Model | Prompt | Boards | Canvases | Canvas tag, median ms | Page written, median ms | Cost $ |",
         "|---|---|---|---|---|---|---|"] + out)


def run_all(models, questions, prompt_set, out):
    """Every question through every model with one set of prompts; resumes a run cut short."""
    os.makedirs(out, exist_ok=True)
    grouped = {}
    for model, price, kind in models:
        path = os.path.join(out, f"{model}.jsonl")
        done = {}
        if os.path.exists(path):
            done = {(r["approach"], r["id"]): r for r in map(json.loads, open(path))}
        with open(path, "a") as f:
            for approach, system in prompt_set.items():
                for q in questions:
                    row = done.get((approach, q["id"]))
                    if row is None:
                        run = run_claude if kind == "claude" else run_openai
                        try:
                            chunks, tokens_in, tokens_out = run(model, approach, q, system)
                        except Exception as error:  # one failure shouldn't lose the rest
                            print(model, approach, q["id"], "failed:", type(error).__name__, flush=True)
                            continue
                        cost = tokens_in * price[0] / 1e6 + tokens_out * price[1] / 1e6
                        row = {"prompt": "morse", "approach": approach, "id": q["id"], "model": model,
                               "text": "".join(c[1] for c in chunks), "chunks": chunks, "cost": cost}
                        f.write(json.dumps(row) + "\n")
                        f.flush()
                        print(os.path.basename(out), model, approach, q["id"], chunks[-1][0] if chunks else 0, "ms",
                              flush=True)
                    grouped.setdefault((model, approach), []).append(row)
    table = summarize(grouped)
    open(os.path.join(out, "summary.md"), "w").write(table + "\n")
    print(table)
    return sum(r["cost"] for g in grouped.values() for r in g)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--claude", nargs="*", default=list(CLAUDE), help="Claude models (default: all three)")
    parser.add_argument("--openai", nargs="*", default=[], help="OpenAI models, e.g. gpt-6-luna")
    parser.add_argument("--openai-price", nargs=2, type=float, metavar=("IN", "OUT"),
                        help="$ per million tokens, for a model not in OPENAI")
    parser.add_argument("--approach", choices=list(PROMPTS), help="only this prompt (default: both)")
    parser.add_argument("--source", help="read Morse's prompt from this git revision, e.g. origin/main")
    parser.add_argument("--compare", metavar="REF",
                        help="a before and after: REF's prompt into <out>/before, this checkout's into <out>/after")
    parser.add_argument("--keychain", action="store_true",
                        help="keys not already in the environment come from Morse's Settings (read with "
                             "/usr/bin/security; macOS may ask you to allow it once; never shown)")
    parser.add_argument("--out", default=os.path.join(here, "results", "cloud"))
    args = parser.parse_args()

    def pick(prompt_set):
        return {args.approach: prompt_set[args.approach]} if args.approach else prompt_set

    if args.compare:
        runs = [(pick(prompts(args.compare)), os.path.join(args.out, "before")),
                (pick(prompts()), os.path.join(args.out, "after"))]
    else:
        runs = [(pick(prompts(args.source)), args.out)]
    unpriced = [m for m in args.openai if m not in OPENAI]
    if unpriced and not args.openai_price:
        sys.exit(f"{unpriced} need --openai-price IN OUT from OpenAI's pricing page")

    questions = json.load(open(os.path.join(here, "questions.json")))
    models = [(m, CLAUDE[m]["price"], "claude") for m in args.claude]
    models += [(m, OPENAI.get(m) or tuple(args.openai_price), "openai") for m in args.openai]
    rows = estimate([(m, p) for m, p, _ in models], questions, [r[0] for r in runs])
    calls = len(questions) * sum(len(r[0]) for r in runs) * len(models)
    print(f"{len(questions)} questions x {sum(len(r[0]) for r in runs)} prompts x {len(models)} models = {calls} calls")
    for model, cost in rows:
        print(f"  {model}: about ${cost:.2f}")
    print(f"  total: about ${sum(c for _, c in rows):.2f} (an upper estimate: pages cut short cost less)")
    if input("Send them now, with your keys? [y/N] ").strip().lower() != "y":
        sys.exit("Nothing sent.")
    if args.keychain:
        for env, account in [("ANTHROPIC_API_KEY", "anthropic"), ("OPENAI_API_KEY", "openai-compatible:api.openai.com")]:
            if not os.environ.get(env):
                key = keychain(account)
                if key:
                    os.environ[env] = key

    spent = sum(run_all(models, questions, prompt_set, out) for prompt_set, out in runs)
    print(f"Spent ${spent:.2f}. Board rows score with ./score.sh <out>/<model>.jsonl")


if __name__ == "__main__":
    main()
