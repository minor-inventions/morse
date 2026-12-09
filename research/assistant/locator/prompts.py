"""The prompts every model contender gets, local or cloud, so their numbers compare."""

import json
import re


def described(case):
    """What Morse tells the brain about the screen (Screen.described), without pixel sizes."""
    lines = ["App: Benchmark", "What's in the window, outermost first:"]
    for e in case.get("elements") or []:
        label = " ".join(e["label"].split())[:600]
        if label:
            lines.append(f"[{e['id']}] {e['role']}: {label}")
    return "\n".join(lines)


def pixels(case, size):
    """v2: the brain points from pixels in the picture it was sent."""
    w, h = size
    return (
        f"The picture of the window is {w} × {h} pixels. The user asked where this is: \"{case['reference']}\". "
        f"Reply with only its centre as a mark, [[point @x,y]], counted in the picture's pixels from its top-left "
        f"corner. If it isn't on screen, reply NONE."
    )


def numbered(case):
    """Set-of-Mark: controls carry their number on the picture; the brain names one."""
    return (
        "<screen>\n" + described(case) + "\nIn the picture, each control's number is drawn in a small orange tag "
        f"at its top-left corner.\n</screen>\n\nThe user asked where this is: \"{case['reference']}\". Reply with "
        "only the number of the element it is, as [[point 12]]. If no numbered element is it, reply NONE."
    )


def describe(case):
    """Morse v3: the brain names the thing the way it shows on screen; the locator finds it."""
    screen = described(case) if case.get("elements") else "App: Benchmark\n(Only a picture of the window.)"
    return (
        "<screen>\n" + screen + "\n</screen>\n\n"
        f"The user asked where this is: \"{case['reference']}\". Reply with only one mark naming it in quotes "
        "exactly as it shows on screen: its visible words or label, then what kind of thing it is when that helps, "
        "like [[point \"Export button\"]]. When the description lists it with a number, add the number: "
        "[[point 12 \"Export button\"]]. For text, quote a few of its words exactly. Never write coordinates. "
        "If it isn't on screen, reply NONE."
    )


def grounder(case):
    """Holo2's own prompt (H company cookbook): a click point, 0–1000 on each axis."""
    return (
        "Localize an element on the GUI image according to the provided target and output a click position.\n"
        " * You must output a valid JSON following the format: {\"x\": int, \"y\": int}\n"
        f"Your target is:\n{case['reference']}"
    )


def parse_pixels(text):
    m = re.search(r"@\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)", text) or re.search(
        r"(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)", text)
    return (float(m.group(1)), float(m.group(2))) if m and "NONE" not in text.upper()[:6] else None


def parse_number(text):
    # Small models drop a bracket: "[3]" and "3" count as well as [[point 3]].
    m = re.search(r"\[\[\s*point\s+#?(\d+)", text) or re.fullmatch(r"\s*\[*\s*#?(\d+)\s*\]*\s*", text)
    return int(m.group(1)) if m else None


def parse_mark(text):
    """A description and maybe a number from [[point 12 "Export button"]]."""
    m = re.search(r"\[\[\s*\w+\s*(#?\d+)?\s*[\"“](.+?)[\"”]", text)
    if not m:
        return None
    number = int(m.group(1).lstrip("#")) if m.group(1) else None
    return m.group(2), number


def parse_grounder(text):
    try:
        d = json.loads(re.search(r"\{.*?\}", text, re.S).group())
        return float(d["x"]), float(d["y"])
    except Exception:
        m = re.findall(r"-?\d+(?:\.\d+)?", text)
        return (float(m[0]), float(m[1])) if len(m) >= 2 else None


def to_points(case, x, y, size=None):
    """A model's point (picture pixels when `size` is given, else 0–1000) in screen points."""
    wx, wy, ww, wh = case["window"]
    if size:
        return [wx + x * ww / size[0], wy + y * wh / size[1]]
    return [wx + x / 1000 * ww, wy + y / 1000 * wh]
