#!/usr/bin/env python3
"""Writes src/tables.blood: the Unicode properties `std.text` doesn't have.

Python's `unicodedata` is the source. `scripts/core.sh test` runs this with `--check`.
"""

import sys
import unicodedata as u
from pathlib import Path

# Other versions of Python know other characters, which would look like a change here.
UNICODE = "16.0.0"
if u.unidata_version != UNICODE:
    note = f"needs a Python with Unicode {UNICODE} (3.14), and this one has {u.unidata_version}"
    if "--check" not in sys.argv:
        sys.exit(f"tables: {note}")
    print(f"tables: not checked: {note}")
    sys.exit(0)

ALL = [c for c in range(0x110000) if not 0xD800 <= c <= 0xDFFF]
# Other_Grapheme_Extend outside Mn and Me, which `unicodedata` can't tell us (PropList.txt).
EXTEND = {
    0x09BE, 0x09D7, 0x0B3E, 0x0B57, 0x0BBE, 0x0BD7, 0x0CC0, 0x0CC2, 0x0CC7, 0x0CC8, 0x0CCA, 0x0CCB, 0x0CD5, 0x0CD6,
    0x0D3E, 0x0D57, 0x0DCF, 0x0DDF, 0x1715, 0x1734, 0x1B35, 0x1B3B, 0x1B3D, 0x1B43, 0x1B44, 0x1BAA, 0x1BF2, 0x1BF3,
    0x200C, 0x302E, 0x302F, 0xA953, 0xA9C0, 0xFF9E, 0xFF9F, 0x111C0, 0x11235, 0x1133E, 0x1134D, 0x11357, 0x113B8,
    0x113C2, 0x113C5, 0x113C7, 0x113C8, 0x113C9, 0x113CF, 0x114B0, 0x114BD, 0x115AF, 0x116B6, 0x11930, 0x1193D,
    0x16FF0, 0x16FF1, 0x1D165, 0x1D166, *range(0x1D16D, 0x1D173), *range(0xE0020, 0xE0080),
}  # fmt: skip


def ranges(match) -> list[int]:
    out: list[int] = []
    for c in ALL:
        if match(chr(c)):
            if out and out[-1] == c - 1:
                out[-1] = c
            else:
                out += [c, c]
    return out


def table(name: str, doc: str, values: list[int]) -> str:
    lines, line = [], "   "
    for value in values:
        if len(line) + 9 > 110:
            lines, line = [*lines, line], "   "
        line += f" {value},"
    return f"/// {doc}\npriv const {name}: [u32; {len(values)}] = [\n" + "\n".join([*lines, line]) + "\n]\n"


marks = []
for c in ALL:
    if weight := u.combining(chr(c)):
        marks += [c, weight]
pairs = []
for c in ALL:
    form = u.decomposition(chr(c))
    if form and not form.startswith("<"):
        parts = [int(part, 16) for part in form.split()]
        pairs += [c, parts[0], parts[1] if len(parts) == 2 else 0]
joins = []
for at in range(0, len(pairs), 3):
    whole, first, second = pairs[at : at + 3]
    if second and u.normalize("NFC", chr(first) + chr(second)) == chr(whole):
        joins.append((first, second, whole))
joins = [value for join in sorted(joins) for value in join]

out = [
    "// Written by scripts/tables.py. Don't edit.",
    "namespace morse.text\n",
    table("UPPERCASE", "Uppercase, as first and last scalar of each run.", ranges(str.isupper)),
    table("LOWERCASE", "Lowercase.", ranges(str.islower)),
    table("NUMERIC", "Has a numeric value.", ranges(lambda c: u.numeric(c, None) is not None)),
    table("DIGIT", "Category Nd: a regular expression's `\\d`.", ranges(lambda c: u.category(c) == "Nd")),
    table("WORD_EXTRA", "In a regular expression's `\\w` besides letters.",
          ranges(lambda c: u.category(c)[0] == "M" or u.category(c) in ("Nd", "Pc") or c in "\u200c\u200d")),
    table("BOUNDARY_SKIP", "Passed over by a regular expression's `\\b`.",
          ranges(lambda c: u.category(c) in ("Mn", "Me", "Cf") or ord(c) in EXTEND)),
    table("COMBINING", "Scalar, then its canonical combining class.", marks),
    table("DECOMPOSED", "Scalar, then the one or two it decomposes to (0: only one).", pairs),
    table("COMPOSED", "Two scalars, then the one they compose to.", joins),
]  # fmt: skip
path = Path(__file__).resolve().parent.parent / "src/tables.blood"
text = "\n".join(out)
if "--check" in sys.argv:
    sys.exit(0 if path.read_text() == text else f"{path} is out of date: run {Path(__file__).name}")
path.write_text(text)
