"""Claude structured responses from public, comma-delimited field descriptions."""
import re


def from_format(description):
    names = re.sub(r"\([^()]*\)", "", description).split(", each ")[0]
    fields = [name.strip(" .") for name in names.replace(" and ", ",").split(",")]
    if len(fields) != len(set(fields)) or not all(name.isidentifier() for name in fields):
        raise ValueError("Expected distinct field names in the public report format")
    return {"type": "object", "required": fields, "additionalProperties": False,
            "properties": {field: {"type": "string"} for field in fields}}
