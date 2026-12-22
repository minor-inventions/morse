"""Generate offline blind review packets. Only independently agreed routes enter evaluation."""

import argparse
import collections
import hashlib
import html
import json
import os
import random
from pathlib import Path

from corpus import ROOT, SCHEMA

SOURCE = ROOT / ".build/intent-real/mac-test.json"
OUTPUT = ROOT / ".build/intent-mac/review"
CAPABILITY = {
    "act": "input",
    "continueAction": "input",
    "createInApp": "input",
    "inspectComputer": "observe",
}


def items(rows):
    result = {}
    for text, context, *_ in rows:
        uid = hashlib.sha256(json.dumps([text, context]).encode()).hexdigest()[:20]
        if uid in result:
            raise ValueError("Duplicate review item")
        result[uid] = [text, context]
    return result


def contributions(reports):
    contexts = [
        "drawing",
        "fresh",
        "fresh",
        "drawing",
        "fresh",
        "expired",
        "conversation",
        "conversation",
        "drawing",
        "drawing",
    ]
    records = {}
    permissions = {}
    for report in reports:
        if report.get("purpose") != "morse-evaluation-v1":
            raise ValueError("Missing or unknown consent scope")
        for index, text, permission in report["answers"]:
            if (
                type(index) is not int
                or not 0 <= index < len(contexts)
                or permission not in ("input", "observe", "none")
                or not isinstance(text, str)
                or not 0 < len(text.strip()) <= 180
            ):
                raise ValueError("Invalid response")
            record = items([[" ".join(text.split()), contexts[index]]])
            uid = next(iter(record))
            if uid in permissions and permissions[uid] != permission:
                permissions[uid] = "conflict"
            else:
                permissions[uid] = permission
            records.update(record)
    return records, permissions


def prepare(records, folder, community=False):
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    template = Path(__file__).with_name("review.html").read_text()
    notice = (
        (ROOT / "Packages/MorseKit/Sources/MorseShell/Resources/INTENT-NOTICES.txt")
        .read_text()
        .split("AgentNet,")[-1]
    )
    if community:
        notice = "Voluntary Mac examples. Evaluation only. Do not publish or train on this text."
        template = template.replace("AgentNet,REVIEW_NOTICE", "REVIEW_NOTICE")
    ids = sorted(records)
    for start in range(0, len(ids), 40):
        for seat in ("A", "B"):
            packet = ids[start : start + 40]
            random.Random(f"{seat}-{start}").shuffle(packet)
            data = [[uid, *records[uid]] for uid in packet]
            page = (
                template.replace("REVIEW_NOTICE", html.escape(notice))
                .replace("REVIEW_SEAT", seat)
                .replace("REVIEW_ROWS", json.dumps(data).replace("<", r"\u003c"))
            )
            (folder / f"batch-{start // 40 + 1:02}-{seat}.html").write_text(page)


def merge(records, files, permissions=None):
    votes = collections.defaultdict(dict)
    for report in files:
        seat = report["seat"]
        if seat not in ("A", "B"):
            raise ValueError("Unknown review assignment")
        for uid, (label, permission) in report["votes"].items():
            if (
                uid not in records
                or label not in SCHEMA
                or permission not in ("none", "observe", "input")
            ):
                raise ValueError("Invalid judgment or packet version")
            if seat in votes[uid]:
                raise ValueError("Duplicate review assignment")
            votes[uid][seat] = (label, permission)
    accepted = []
    pending = {}
    for uid, row in records.items():
        pair = votes[uid]
        if len(pair) != 2:
            pending[uid] = "incomplete"
        elif pair["A"] != pair["B"]:
            pending[uid] = "disagree"
        else:
            label, permission = pair["A"]
            if CAPABILITY.get(label, "none") != permission or (
                permissions is not None and permissions[uid] != permission
            ):
                pending[uid] = "permission conflict"
            else:
                accepted.append([*row, label, "reviewed"])
    return accepted, pending


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("reports", nargs="*", type=Path)
    parser.add_argument(
        "--contributions",
        type=Path,
        help="Directory containing manually screened evaluation-only JSON submissions",
    )
    args = parser.parse_args()
    permissions = None
    if args.contributions:
        OUTPUT = OUTPUT.parent / "community"
        records, permissions = contributions(
            [
                json.loads(p.read_text())
                for p in sorted(args.contributions.glob("*.json"))
            ]
        )
        if not records:
            raise ValueError("No contributed examples")
    else:
        records = items(json.loads(SOURCE.read_text()))
    if not args.reports:
        prepare(records, OUTPUT, permissions is not None)
        print(len(records), "items, two assignments each")
    else:
        accepted, pending = merge(
            records, [json.loads(f.read_text()) for f in args.reports], permissions
        )
        OUTPUT.mkdir(parents=True, exist_ok=True)
        (OUTPUT / "agreed.json").write_text(json.dumps(accepted))
        (OUTPUT / "pending.json").write_text(json.dumps(pending))
        print(len(accepted), "agreed", collections.Counter(pending.values()))
