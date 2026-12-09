"""Runs the 30 questions through cloud brains with Morse's own prompt, twice each: as a
local brain gets it (the board only) and as a cloud brain gets it (the board and the
canvas, ADR 0036). Keeps when each piece of text arrived, like generate.py, so score.sh can
score the board rows and the summary can time the canvas.

    python3 -m venv .venv && .venv/bin/pip install anthropic openai
    ant auth login                      # or export ANTHROPIC_API_KEY=...
    .venv/bin/python -I bench_cloud.py  # Claude Haiku, Sonnet and Opus 5.5

    # Optionally OpenAI too, with its prices per million tokens (in, out) from its pricing page:
    OPENAI_API_KEY=... .venv/bin/python -I bench_cloud.py --openai gpt-6.1-terra --openai-price 2 8

Prints what it will cost first and asks y/n; nothing is sent before a yes. It calls the
providers with your own keys, so it never runs in CI or from a build session. The prompt is
read from Morse's source (MorseModels/Assistant.swift), so it's always what the app sends.
"""
import argparse, json, os, re, sys, time

here = os.path.dirname(os.path.abspath(__file__))
repo = os.path.abspath(os.path.join(here, "..", "..", ".."))
sys.path.insert(0, here)
from prompts import message  # noqa: E402  Morse's user message: the screen first

# Morse's own request settings per model (MorseModels/CleanupModel.swift), and Anthropic's
# list prices per million tokens (input, output), December 2026.
CLAUDE = {
    "claude-haiku-5-5": dict(thinking="disabled", price=(0.10, 0.50)),
    "claude-sonnet-5-5": dict(thinking="between_tools", price=(2.00, 10.00)),
    "claude-opus-5-5": dict(thinking=None, price=(4.00, 20.00)),
}
# Output we expect at most, per row, for the estimate: an answer, or an answer and a page.
EXPECT_OUT = {"board": 400, "canvas": 1800}


def swift_string(source, name):
    """A `static let <name> = \"\"\" ... \"\"\"` from Swift, as the app sees it."""
    m = re.search(r'static let ' + name + r' = """\n(.*?)\n\s*"""', source, re.S)
    lines = [line[8:] if line.startswith("        ") else line.lstrip() for line in m.group(1).split("\n")]
    text = "\n".join(lines)
    return re.sub(r"\\\n", "", text).replace("\\\\", "\\")


source = open(os.path.join(repo, "Packages/MorseKit/Sources/MorseModels/Assistant.swift")).read()
SYSTEM = swift_string(source, "system")
CANVAS = swift_string(source, "canvas")
PROMPTS = {"board": SYSTEM, "canvas": SYSTEM + "\n\n" + CANVAS}
MAX_TOKENS = {"board": 1024, "canvas": 4096}


def estimate(models, questions):
    rows = []
    for model, price in models:
        cost = 0.0
        for approach, prompt in PROMPTS.items():
            for q in questions:
                tokens_in = (len(prompt) + len(message(q))) / 3.5
                cost += tokens_in * price[0] / 1e6 + EXPECT_OUT[approach] * price[1] / 1e6
        rows.append((model, cost))
    return rows


def run_claude(model, approach, q):
    import anthropic

    client = anthropic.Anthropic()
    kwargs = dict(
        model=model, max_tokens=MAX_TOKENS[approach], system=PROMPTS[approach],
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


def run_openai(model, approach, q):
    import openai

    client = openai.OpenAI()
    start = time.perf_counter()
    chunks, usage = [], None
    stream = client.chat.completions.create(
        model=model, stream=True, stream_options={"include_usage": True}, reasoning_effort="none",
        messages=[{"role": "system", "content": PROMPTS[approach]}, {"role": "user", "content": message(q)}],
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


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--claude", nargs="*", default=list(CLAUDE), help="Claude models (default: all three)")
    parser.add_argument("--openai", nargs="*", default=[], help="OpenAI models, e.g. gpt-6.1-terra")
    parser.add_argument("--openai-price", nargs=2, type=float, metavar=("IN", "OUT"), help="$ per million tokens")
    parser.add_argument("--out", default=os.path.join(here, "results", "cloud"))
    args = parser.parse_args()
    if args.openai and not args.openai_price:
        sys.exit("--openai needs --openai-price IN OUT from OpenAI's pricing page")

    questions = json.load(open(os.path.join(here, "questions.json")))
    models = [(m, CLAUDE[m]["price"], "claude") for m in args.claude]
    models += [(m, tuple(args.openai_price), "openai") for m in args.openai]
    rows = estimate([(m, p) for m, p, _ in models], questions)
    print(f"{len(questions)} questions x 2 prompts x {len(models)} models = {len(questions) * 2 * len(models)} calls")
    for model, cost in rows:
        print(f"  {model}: about ${cost:.2f}")
    print(f"  total: about ${sum(c for _, c in rows):.2f} (an upper estimate: pages cut short cost less)")
    if input("Send them now, with your keys? [y/N] ").strip().lower() != "y":
        sys.exit("Nothing sent.")

    os.makedirs(args.out, exist_ok=True)
    grouped = {}
    for model, price, kind in models:
        path = os.path.join(args.out, f"{model}.jsonl")
        done = {}
        if os.path.exists(path):
            done = {(r["approach"], r["id"]): r for r in map(json.loads, open(path))}
        with open(path, "a") as f:
            for approach in PROMPTS:
                for q in questions:
                    row = done.get((approach, q["id"]))
                    if row is None:
                        run = run_claude if kind == "claude" else run_openai
                        try:
                            chunks, tokens_in, tokens_out = run(model, approach, q)
                        except Exception as error:  # one failure shouldn't lose the rest
                            print(model, approach, q["id"], "failed:", type(error).__name__, flush=True)
                            continue
                        cost = tokens_in * price[0] / 1e6 + tokens_out * price[1] / 1e6
                        row = {"prompt": "morse", "approach": approach, "id": q["id"], "model": model,
                               "text": "".join(c[1] for c in chunks), "chunks": chunks, "cost": cost}
                        f.write(json.dumps(row) + "\n")
                        f.flush()
                        print(model, approach, q["id"], chunks[-1][0] if chunks else 0, "ms", flush=True)
                    grouped.setdefault((model, approach), []).append(row)
    table = summarize(grouped)
    open(os.path.join(args.out, "summary.md"), "w").write(table + "\n")
    print(table)
    print(f"Spent ${sum(r['cost'] for g in grouped.values() for r in g):.2f}. Board rows score with "
          f"./score.sh {args.out}/<model>.jsonl")


if __name__ == "__main__":
    main()
