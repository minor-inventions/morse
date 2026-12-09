#!/usr/bin/env python3
"""Image generation, measured: three explainer pictures from each provider you have a key for.

Run it yourself (it spends a little money on your keys):

    python3 -I research/assistant/rich-visuals/bench_images.py            # plan, cost, y/n, run
    python3 -I research/assistant/rich-visuals/bench_images.py --dry-run  # plan and cost only

Keys come only from the environment: OPENAI_API_KEY, GEMINI_API_KEY, RECRAFT_API_KEY,
BFL_API_KEY. A provider without a key is skipped. Keys are never printed or written. Nothing
is sent before you answer y. Standard library only.

For each picture it records seconds to the first visible pixels (the first partial image, when
the provider streams) and to the final image, and saves every image (partials too) in
results/images/<provider>/. A summary lands in results/images/summary.tsv.

Model ids move fast: they're flags, and the defaults are what the providers' docs listed on
2026-12-09 (docs/research/rich-visuals.md). Check them before a run.
"""
import argparse
import base64
import json
import os
import sys
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE / "results" / "images"

PROMPTS = {
    "fridge": "An educational infographic titled 'How a Refrigerator Works': an open fridge in "
    "cutaway with the compressor, condenser coils, expansion valve and evaporator coils, arrows "
    "for refrigerant flow and heat leaving into the room, every part labelled in clean "
    "sans-serif text. Flat illustration, white background, landscape.",
    "car": "A labelled side cutaway of a petrol car: battery, engine, transmission, driveshaft, "
    "differential, fuel tank, with an arrow for power flowing from engine to rear wheels. Clean "
    "technical illustration, a few colours, white background, landscape.",
    "four-stroke": "How a four-stroke engine works: four small panels, intake, compression, power, "
    "exhaust, each showing the piston and valves and labelled. Simple flat diagram, white "
    "background, landscape.",
}

# Rough list prices per image at about 1024 px, USD (docs/research/rich-visuals.md).
PRICE = {"openai": 0.06, "openai-svg": 0.12, "gemini": 0.07, "recraft": 0.08, "bfl": 0.03}


def post(url, body, headers, stream=False):
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json", **headers})
    return urllib.request.urlopen(req, timeout=300) if stream else \
        json.loads(urllib.request.urlopen(req, timeout=300).read())


def get(url, headers):
    req = urllib.request.Request(url, headers=headers)
    return json.loads(urllib.request.urlopen(req, timeout=60).read())


def save(folder, name, data):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / name).write_bytes(data)


def openai(args, key, pid, prompt):
    """Images API, streamed: partial images first, then the final one."""
    folder, t0, first = OUT / "openai", time.time(), None
    body = {"model": args.openai_model, "prompt": prompt, "size": "1536x1024",
            "quality": args.openai_quality, "output_format": "jpeg", "stream": True,
            "partial_images": 2}
    resp = post("https://api.openai.com/v1/images/generations", body,
                {"Authorization": f"Bearer {key}"}, stream=True)
    for raw in resp:
        line = raw.decode().strip()
        if not line.startswith("data:"):
            continue
        event = json.loads(line[5:])
        b64 = event.get("b64_json") or event.get("partial_image_b64")
        if not b64:
            continue
        kind = event.get("type", "")
        if "partial" in kind:
            first = first or time.time() - t0
            save(folder, f"{pid}-partial{event.get('partial_image_index', 0)}.jpg", base64.b64decode(b64))
        else:
            save(folder, f"{pid}.jpg", base64.b64decode(b64))
    final = time.time() - t0
    return first or final, final


def openai_svg(args, key, pid, prompt):
    """Images API with SVG output (no streaming allowed)."""
    t0 = time.time()
    body = {"model": args.openai_svg_model, "prompt": prompt, "output_format": "svg", "n": 1}
    data = post("https://api.openai.com/v1/images/generations", body, {"Authorization": f"Bearer {key}"})
    item = data["data"][0]
    svg = item.get("svg") or base64.b64decode(item["b64_json"]).decode()
    save(OUT / "openai-svg", f"{pid}.svg", svg.encode())
    t = time.time() - t0
    return t, t


def gemini(args, key, pid, prompt):
    t0 = time.time()
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{args.gemini_model}:generateContent"
    body = {"contents": [{"parts": [{"text": prompt}]}],
            "generationConfig": {"responseModalities": ["IMAGE"]}}
    data = post(url, body, {"x-goog-api-key": key})
    for part in data["candidates"][0]["content"]["parts"]:
        inline = part.get("inlineData") or part.get("inline_data")
        if inline:
            save(OUT / "gemini", f"{pid}.png", base64.b64decode(inline["data"]))
    t = time.time() - t0
    return t, t


def recraft(args, key, pid, prompt):
    t0 = time.time()
    body = {"prompt": prompt, "model": args.recraft_model, "style": "vector_illustration",
            "size": "1536x1024", "response_format": "url"}
    data = post("https://external.api.recraft.ai/v1/images/generations", body,
                {"Authorization": f"Bearer {key}"})
    url = data["data"][0]["url"]
    save(OUT / "recraft", f"{pid}.svg", urllib.request.urlopen(url, timeout=60).read())
    t = time.time() - t0
    return t, t


def bfl(args, key, pid, prompt):
    t0 = time.time()
    job = post(f"https://api.bfl.ai/v1/{args.bfl_model}", {"prompt": prompt, "width": 1440, "height": 960},
               {"x-key": key})
    while True:
        time.sleep(0.5)
        poll = get(job["polling_url"], {"x-key": key})
        if poll.get("status") == "Ready":
            save(OUT / "bfl", f"{pid}.jpg", urllib.request.urlopen(poll["result"]["sample"], timeout=60).read())
            break
        if poll.get("status") not in ("Pending", "Processing", "Queued"):
            raise RuntimeError(f"bfl: {poll.get('status')}")
    t = time.time() - t0
    return t, t


RUNNERS = [("openai", "OPENAI_API_KEY", openai), ("openai-svg", "OPENAI_API_KEY", openai_svg),
           ("gemini", "GEMINI_API_KEY", gemini), ("recraft", "RECRAFT_API_KEY", recraft),
           ("bfl", "BFL_API_KEY", bfl)]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--only", nargs="*", help="providers to run: " + " ".join(n for n, _, _ in RUNNERS))
    p.add_argument("--openai-model", default="gpt-image-2.5-flare")
    p.add_argument("--openai-quality", default="medium")
    p.add_argument("--openai-svg-model", default="gpt-image-2.6-flare")
    p.add_argument("--gemini-model", default="gemini-3.1-flash-image")
    p.add_argument("--recraft-model", default="recraftv4")
    p.add_argument("--bfl-model", default="flux-2-pro")
    args = p.parse_args()

    plan = [(n, os.environ.get(env), fn) for n, env, fn in RUNNERS
            if (not args.only or n in args.only)]
    have = [(n, k, fn) for n, k, fn in plan if k]
    skipped = [n for n, k, _ in plan if not k]
    cost = sum(PRICE[n] for n, _, _ in have) * len(PROMPTS)
    print(f"Pictures: {', '.join(PROMPTS)} ({len(PROMPTS)})")
    print(f"Providers with a key: {', '.join(n for n, _, _ in have) or 'none'}")
    if skipped:
        print(f"Skipped, no key in the environment: {', '.join(skipped)}")
    print(f"Estimated cost: about ${cost:.2f} on your own keys")
    if args.dry_run or not have:
        return
    if input("Send? [y/N] ").strip().lower() != "y":
        print("Nothing sent.")
        return
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / "summary.tsv", "a") as tsv:
        for name, key, fn in have:
            for pid, prompt in PROMPTS.items():
                try:
                    first, final = fn(args, key, pid, prompt)
                    row = f"{name}\t{pid}\t{first:.1f}\t{final:.1f}\tok"
                except Exception as e:  # keep going; the error text never holds a key
                    row = f"{name}\t{pid}\t\t\terror: {type(e).__name__}: {str(e)[:120]}"
                print(row)
                tsv.write(row + "\n")
    print(f"Images in {OUT}")


if __name__ == "__main__":
    sys.exit(main())
