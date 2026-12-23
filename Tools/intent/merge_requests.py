"""Combine manually shared Morse files locally. Never read live history or print text."""

import argparse
import json
import os
import re
from pathlib import Path

FORMAT = "morse-requests-v1"


def merge(files):
    by_id = {}
    for payload in files:
        if payload.get("format") != FORMAT or not isinstance(
            payload.get("requests"), list
        ):
            raise ValueError("Expected a Morse request export")
        for row in payload["requests"]:
            if (
                not isinstance(row, dict)
                or set(row) - {"id", "request", "decision", "feedback"}
                or not isinstance(row.get("id"), str)
                or not re.fullmatch("[a-f0-9]{32}", row["id"])
                or not isinstance(row.get("request"), str)
                or not isinstance(row.get("feedback"), str)
            ):
                raise ValueError("Invalid request fields")
            if "decision" in row:
                decision = row["decision"]
                if (
                    not isinstance(decision, dict)
                    or set(decision) - {"before"} != {"context", "route", "source"}
                    or not all(isinstance(v, str) for v in decision.values())
                ):
                    raise ValueError("Invalid decision fields")
            previous = by_id.get(row["id"])
            if previous:
                if previous["request"] != row["request"] or previous.get(
                    "decision"
                ) != row.get("decision"):
                    raise ValueError("Conflicting records for the same request")
                if row["feedback"] == "Unrated":
                    continue
                if previous["feedback"] not in ("Unrated", row["feedback"]):
                    raise ValueError(
                        "Different ratings for the same request. Review the files before merging."
                    )
            by_id[row["id"]] = row
    return {"format": FORMAT, "requests": list(by_id.values())}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    parser.add_argument("-o", "--output", type=Path, required=True)
    args = parser.parse_args()
    os.umask(0o077)
    result = merge(json.loads(path.read_text()) for path in args.files)
    with args.output.open("x") as stream:
        json.dump(result, stream, ensure_ascii=False, indent=2)
    print(len(result["requests"]), "unique requests")
