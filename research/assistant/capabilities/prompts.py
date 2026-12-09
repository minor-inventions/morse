"""The brain prompts for the capability bench (docs/research/assistant-capabilities.md).

`today()` reads Morse's system prompt straight out of MorseModels/Assistant.swift, so the bench
always measures what ships. The other shapes are built from the same paragraphs:

- tags:      today's prompt (speech rules, marks, board) plus one paragraph of action tags.
- registry:  the same tags, but each capability's paragraph only when it applies (marks only
             with a screen). What a capability registry would send.
- tools:     the speech rules only in the prompt; marks, board and actions as native tools.
- routed:    what a perfect router would send: the speech rules and only the wanted
             capability's paragraph (the upper bound of routing first).
- router:    a one-word classifier prompt, for the LLM-router option.
"""
import json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))
SWIFT = os.path.join(HERE, "../../../Packages/MorseKit/Sources/MorseModels/Assistant.swift")


def _swift_string(name):
    src = open(SWIFT).read()
    m = re.search(r'static let ' + name + r' = """\n(.*?)\n\s*"""', src, re.S)
    body = m.group(1)
    body = re.sub(r"\\\n\s*", "", body)          # Swift's line continuation
    lines = [l.strip() for l in body.split("\n")]
    return "\n".join(lines).replace("\n\n", "\0").replace("\n", " ").replace("\0", "\n\n")


SYSTEM = _swift_string("system")
PARAS = SYSTEM.split("\n\n")
# Paragraphs of today's prompt, by job.
SPEECH = "\n\n".join(PARAS[0:3])          # who you are, how to speak, the screen rule
MARKS = PARAS[3]
BOARD = "\n\n".join(PARAS[4:])            # when to draw, how to draw, the worked example

ACTIONS_TAGS = (
    "You can also do a few things on the user's Mac when they ask you to. Write the action "
    "tag first, then one short sentence saying what you're doing: [[do open \"Safari\"]] opens "
    "an app, [[do search \"best ramen in Oakland\"]] searches the web, [[do timer 600]] sets a "
    "timer in seconds, [[do event \"Lunch with Priya\" \"Friday 12:00\"]] adds a calendar "
    "event, [[do remind \"Call the dentist\" \"tomorrow 9:00\"]] adds a reminder, [[do type "
    "\"I'll be ten minutes late\"]] types text into the app in front, [[do click \"Export "
    "button\"]] presses something on screen, [[do music \"lo-fi\"]] plays music. Morse asks "
    "the user before anything that sends, buys or deletes. Only act when the user asks you to "
    "do something; never to answer a question."
)


def tags(screen):
    return SPEECH + "\n\n" + MARKS + "\n\n" + BOARD + "\n\n" + ACTIONS_TAGS


def registry(screen):
    parts = [SPEECH]
    if screen:
        parts.append(MARKS)
    parts += [BOARD, ACTIONS_TAGS]
    return "\n\n".join(parts)


def routed(intent):
    """What a perfect router would send: the speech rules and only the wanted capability."""
    return SPEECH + {"answer": "", "point": "\n\n" + MARKS, "board": "\n\n" + BOARD,
                     "act": "\n\n" + ACTIONS_TAGS}[intent]


TOOLS_SPEECH = SPEECH + (
    "\n\nYou have tools. Say your first short sentence before calling a tool when you can, so "
    "the user hears you at once. Use point only when it helps the user find something on "
    "the screen. Use draw_board only when a picture explains better than words. Use the "
    "action tools only when the user asks you to do something, never to answer a question."
)


def _fn(name, desc, props, required):
    return {"type": "function", "function": {"name": name, "description": desc, "parameters": {
        "type": "object", "properties": props, "required": required}}}


S = {"type": "string"}
TOOLS = [
    _fn("point", "Point at a thing in the front window while you talk about it. Name it as it shows on screen.",
        {"kind": {"type": "string", "enum": ["point", "circle", "highlight", "underline", "arrow", "label"]},
         "target": S, "note": S}, ["kind", "target"]),
    _fn("draw_board", "Draw a new picture on a board while you talk: a flow of boxes and arrows, a timeline, a comparison table or a bar chart.",
        {"kind": {"type": "string", "enum": ["flow", "timeline", "compare", "chart"]}, "title": S,
         "pieces": {"type": "array", "items": S, "description": "Each piece, e.g. 'node c Compressor', 'edge c o hot gas', 'event 1957 Sputnik', 'row Setup | a file | a server', 'bar 2024 12.5'"}},
        ["kind", "title", "pieces"]),
    _fn("open_app", "Open an app on the Mac.", {"name": S}, ["name"]),
    _fn("web_search", "Search the web.", {"query": S}, ["query"]),
    _fn("set_timer", "Set a timer.", {"seconds": {"type": "integer"}}, ["seconds"]),
    _fn("add_event", "Add a calendar event.", {"title": S, "when": S}, ["title", "when"]),
    _fn("add_reminder", "Add a reminder.", {"title": S, "when": S}, ["title"]),
    _fn("type_text", "Type text into the app in front.", {"text": S}, ["text"]),
    _fn("click", "Press a button or link on screen.", {"target": S}, ["target"]),
    _fn("play_music", "Play music.", {"query": S}, ["query"]),
]
TOOL_INTENT = {"point": "point", "draw_board": "board"}  # everything else is "act"

ROUTER = (
    "Classify what the user wants from a voice assistant on their Mac. Reply with one word:\n"
    "answer - a spoken answer, including questions about what's on screen\n"
    "point - help finding something on the screen\n"
    "board - an explanation that a diagram, timeline, comparison table or chart would help\n"
    "act - do something: open, search, set, add, remind, type, click, play, send, run"
)


def message(q, screens):
    if q.get("screen"):
        return "<screen>\n" + screens[q["screen"]] + "\n</screen>\n\n" + q["text"]
    return q["text"]


def load():
    # REQUESTS=requests-visuals.json: ADR 0036's 30 questions, written by another session.
    return (json.load(open(os.path.join(HERE, os.environ.get("REQUESTS", "requests.json")))),
            json.load(open(os.path.join(HERE, "screens.json"))),
            json.load(open(os.path.join(HERE, "seed.json"))))
