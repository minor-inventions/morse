"""The capability bench through cloud brains: the 66 requests in requests.json in four shapes
(tags, registry, tools, router), as bench_brain.py runs them locally. Keeps when the first
speakable word arrived, what the brain chose to do, and the tokens each prompt cost.

    python3 -m venv .venv && .venv/bin/pip install anthropic openai
    export ANTHROPIC_API_KEY=...        # or `ant auth login`
    .venv/bin/python -I bench_cloud.py  # Claude Haiku 5.5 and Sonnet 5.5

    # Optionally an OpenAI model too, with its prices per million tokens (in, out):
    OPENAI_API_KEY=... .venv/bin/python -I bench_cloud.py --openai gpt-6-luna --openai-price 0.10 0.40

Prints what it will cost first and asks y/n; nothing is sent before a yes. It uses your own
keys, so it never runs in CI or from a build session. Prompts come from prompts.py, which reads
Morse's own system prompt from MorseModels/Assistant.swift. Writes results/cloud-<model>.jsonl.
"""
import argparse, json, os, re, sys, time

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import prompts  # noqa: E402
from judge import judge, speakable  # noqa: E402

CLAUDE = {  # list prices per million tokens (in, out), December 2026; Morse's request settings
    "claude-haiku-5-5": dict(thinking="disabled", price=(0.10, 0.50)),
    "claude-sonnet-5-5": dict(thinking="between_tools", price=(2.00, 10.00)),
}
MODES = ["tags", "registry", "tools", "router"]


def shape(mode, q, screens):
    user = prompts.message(q, screens)
    if mode == "tags":
        return prompts.tags(q["screen"]), user, None
    if mode == "registry":
        return prompts.registry(q["screen"]), user, None
    if mode == "tools":
        return prompts.TOOLS_SPEECH, user, prompts.TOOLS
    return prompts.ROUTER, q["text"] + (" (a screen is open)" if q["screen"] else " (no screen)"), None


def anthropic_tools(tools):
    return [{"name": t["function"]["name"], "description": t["function"]["description"],
             "input_schema": t["function"]["parameters"]} for t in tools]


def run_claude(model, mode, q, screens):
    import anthropic

    system, user, tools = shape(mode, q, screens)
    kwargs = dict(model=model, max_tokens=8 if mode == "router" else 1024, system=system,
                  messages=[{"role": "user", "content": user}], output_config={"effort": "low"})
    if CLAUDE[model]["thinking"]:
        kwargs["thinking"] = {"type": CLAUDE[model]["thinking"]}
    if tools:
        kwargs["tools"] = anthropic_tools(tools)
    start = time.perf_counter()
    text, events, first_speech, called, spoke_first = "", [], None, [], None
    with anthropic.Anthropic().messages.stream(**kwargs) as stream:
        for event in stream:
            t = round((time.perf_counter() - start) * 1000)
            if event.type == "content_block_start" and event.content_block.type == "tool_use":
                called.append(event.content_block.name)
                if spoke_first is None:
                    spoke_first = first_speech is not None
                events.append([t, "tool:" + event.content_block.name])
            elif event.type == "content_block_delta" and event.delta.type == "text_delta":
                text += event.delta.text
                events.append([t, event.delta.text])
                if first_speech is None and re.search(r"[A-Za-z0-9]", speakable(text)):
                    first_speech = t
        usage = stream.get_final_message().usage
    return text, events, first_speech, called, spoke_first, usage.input_tokens, usage.output_tokens


def run_openai(model, mode, q, screens):
    from openai import OpenAI

    system, user, tools = shape(mode, q, screens)
    kwargs = dict(model=model, stream=True, stream_options={"include_usage": True},
                  messages=[{"role": "system", "content": system}, {"role": "user", "content": user}],
                  max_completion_tokens=16 if mode == "router" else 1024, reasoning_effort="none")
    if tools:
        kwargs["tools"] = tools
    start = time.perf_counter()
    text, events, first_speech, called, spoke_first, usage = "", [], None, [], None, None
    for chunk in OpenAI().chat.completions.create(**kwargs):
        t = round((time.perf_counter() - start) * 1000)
        usage = chunk.usage or usage
        if not chunk.choices:
            continue
        delta = chunk.choices[0].delta
        for call in delta.tool_calls or []:
            if call.function and call.function.name:
                called.append(call.function.name)
                if spoke_first is None:
                    spoke_first = first_speech is not None
                events.append([t, "tool:" + call.function.name])
        if delta.content:
            text += delta.content
            events.append([t, delta.content])
            if first_speech is None and re.search(r"[A-Za-z0-9]", speakable(text)):
                first_speech = t
    return text, events, first_speech, called, spoke_first, usage.prompt_tokens, usage.completion_tokens


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--openai")
    ap.add_argument("--openai-price", nargs=2, type=float)
    ap.add_argument("--only", nargs="*", default=list(CLAUDE))
    args = ap.parse_args()
    requests, screens, _ = prompts.load()
    models = [(m, CLAUDE[m]["price"], run_claude) for m in args.only]
    if args.openai:
        models.append((args.openai, tuple(args.openai_price), run_openai))
    total = 0.0
    for model, price, _ in models:
        cost = 0.0
        for mode in MODES:
            for q in requests:
                system, user, tools = shape(mode, q, screens)
                tokens_in = (len(system) + len(user) + (len(json.dumps(tools)) if tools else 0)) / 3.5 + (400 if tools else 0)
                cost += tokens_in * price[0] / 1e6 + (4 if mode == "router" else 250) * price[1] / 1e6
        print(f"{model}: {len(MODES) * len(requests)} requests, about ${cost:.2f}")
        total += cost
    print(f"In all about ${total:.2f}.")
    if input("Send them now, with your keys? [y/N] ").strip().lower() != "y":
        return
    os.makedirs(os.path.join(here, "results"), exist_ok=True)
    for model, _, run in models:
        out = os.path.join(here, "results", f"cloud-{model}.jsonl")
        done = {(r["mode"], r["id"]) for r in map(json.loads, open(out))} if os.path.exists(out) else set()
        with open(out, "a") as f:
            for mode in MODES:
                for q in requests:
                    if (mode, q["id"]) in done:
                        continue
                    try:
                        text, events, first, called, spoke_first, tin, tout = run(model, mode, q, screens)
                    except Exception as e:  # keep going; the row says what failed
                        print(model, mode, q["id"], "failed:", type(e).__name__)
                        continue
                    did = prompts.TOOL_INTENT.get(called[0], "act") if (mode == "tools" and called) else judge(mode, text)
                    row = dict(mode=mode, id=q["id"], want=q["want"], ok=q["ok"], did=did, first_speech=first,
                               first_event=events[0][0] if events else None, called=called, spoke_first=spoke_first,
                               tokens_in=tin, tokens_out=tout, text=text)
                    f.write(json.dumps(row) + "\n")
                    f.flush()
                    print(model, mode, q["id"], did, q["want"], first)
    print("Done. Summarize with: python3 summarize.py results/cloud-*.jsonl")


if __name__ == "__main__":
    main()
