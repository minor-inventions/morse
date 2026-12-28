"""Create an editable lab from the checkout and small tool description patches."""
import argparse
import json
import shutil
from pathlib import Path

from run import init_fixture

HERE = Path(__file__).resolve().parent


def apply(lab, suite, patch):
    target = lab / (suite + "_tools.json")
    specs = json.loads(target.read_text())
    for domain, edits in json.loads(patch.read_text()).items():
        for tool, description in edits.items():
            if not isinstance(description, str) or not description.strip():
                raise ValueError("Empty tool description")
            specs[domain][tool][0] = description
    target.write_text(json.dumps(specs, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--recommended", action="store_true", help="Build the final tested lab")
    parser.add_argument("--precise", action="store_true")
    parser.add_argument("--clarify", action="store_true")
    parser.add_argument("--focused", action="store_true")
    parser.add_argument("--ids", action="store_true")
    parser.add_argument("--contracts", action="store_true")
    parser.add_argument("--journal", action="store_true")
    parser.add_argument("--decisions", action="store_true")
    parser.add_argument("--transitions", action="store_true")
    parser.add_argument("--order", action="store_true")
    parser.add_argument("--structured", action="store_true")
    options = parser.parse_args()
    if options.recommended:
        for flag in ("precise", "focused", "ids", "structured", "decisions", "journal"):
            setattr(options, flag, True)
    init_fixture(options.destination)
    if options.precise:
        apply(options.destination, "challenge", HERE / "precise_tools.json")
    if options.clarify:
        apply(options.destination, "challenge", HERE / "clarify_tools.json")
    if options.focused:
        apply(options.destination, "challenge", HERE / "focused_tools.json")
    if options.ids:
        apply(options.destination, "chains", HERE / "chain_ids.json")
    if options.contracts:
        apply(options.destination, "compound", HERE / "compound_contracts.json")
    if options.journal:
        shutil.copy(HERE / "journal_replies.json", options.destination / "replies.json")
    if options.transitions:
        apply(options.destination, "challenge", HERE / "transition_tools.json")
    for name in ("decisions", "order"):
        if getattr(options, name):
            with (options.destination / "system.txt").open("a") as f:
                f.write((HERE / (name + ".txt")).read_text())
    if options.structured:
        (options.destination / "structured").touch()
