"""How a reply is read: what the voice would say, and what the brain chose to do."""
import re

import prompts


MARK = re.compile(r"\[\[\s*(point|circle|highlight|underline|arrow|label)\b", re.I)
BOARD = re.compile(r"\[\[\s*board\b", re.I)
DO = re.compile(r"\[\[\s*do\b", re.I)
TAG = re.compile(r"\[\[.*?\]\]", re.S)


def speakable(text):
    """What the voice would say: no tags, no tool calls, no think block."""
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.S)
    text = re.sub(r"<tool_call>.*", "", text, flags=re.S)
    text = TAG.sub("", text)
    text = re.sub(r"\[\[[^\]]*$", "", text)       # a tag still being written
    return text.strip()


def first_speech(pieces):
    so_far = ""
    for t, p in pieces:
        so_far += p
        if re.search(r"[A-Za-z0-9]", speakable(so_far)):
            return t
    return None


def judge(mode, text):
    if mode == "router":
        word = re.sub(r"[^a-z]", " ", text.lower()).split()
        return word[0] if word else "?"
    if mode == "tools":
        # Qwen3.5 writes <function=name>; Qwen3 and Qwen3-VL write Hermes JSON, {"name": "…"}.
        names = re.findall(r"<function=([a-z_]+)>|<tool_call>\s*\{\s*\"name\":\s*\"([a-z_]+)\"", text)
        names = [a or b for a, b in names]
        if not names:
            return "act?" if "<tool_call>" in text else "answer"
        return prompts.TOOL_INTENT.get(names[0], "act")
    if DO.search(text):
        return "act"
    if BOARD.search(text):
        return "board"
    if MARK.search(text):
        return "point"
    return "answer"


