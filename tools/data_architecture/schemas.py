"""Canonical entity schema registry + record validator.

Schema file: data/canonical/schemas/entities.json
Each entity: {"fields": {name: {"type","req","desc"}}, "notes"}.
Field types: str,int,num,bool,id,idlist,enum[str...],obj,any,
unresolved (marker object {"$unresolved": reason}).
Unknown fields are preserved and reported, never dropped.
"""

from __future__ import annotations

import json
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCHEMA_PATH = os.path.join(
    ROOT, "data", "canonical", "schemas", "entities.json"
)

_TYPE_CHECKS = {
    "str": lambda v: isinstance(v, str),
    "int": lambda v: isinstance(v, int) and not isinstance(v, bool),
    "num": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "bool": lambda v: isinstance(v, bool),
    "id": lambda v: isinstance(v, str),
    "idlist": lambda v: isinstance(v, list),
    "obj": lambda v: isinstance(v, dict),
    "any": lambda v: True,
}


def load_schema(path: str = SCHEMA_PATH) -> dict:
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def entity_names(schema: dict) -> list[str]:
    return sorted(schema.get("entities", {}).keys())


def _is_unresolved(v) -> bool:
    return isinstance(v, dict) and "$unresolved" in v


def validate_record(entity: str, record: dict, schema: dict) -> list[str]:
    errors = []
    spec = schema.get("entities", {}).get(entity)
    if spec is None:
        return [f"unknown entity type {entity!r}"]
    fields = spec.get("fields", {})
    if not isinstance(record, dict):
        return ["record is not an object"]
    for name, fspec in fields.items():
        req = fspec.get("req", False)
        if name not in record:
            if req:
                errors.append(f"{entity}.{name}: required field missing")
            continue
        val = record[name]
        if _is_unresolved(val):
            continue  # explicit unresolved marker is legal
        ftype = fspec.get("type", "any")
        if ftype.startswith("enum"):
            allowed = fspec.get("values", [])
            if val not in allowed:
                errors.append(
                    f"{entity}.{name}: {val!r} not in {allowed}")
            continue
        check = _TYPE_CHECKS.get(ftype)
        if check is None:
            continue
        if not check(val):
            errors.append(
                f"{entity}.{name}: expected {ftype}, got {type(val).__name__}")
    return errors


def unknown_fields(entity: str, record: dict, schema: dict) -> list[str]:
    spec = schema.get("entities", {}).get(entity)
    if spec is None or not isinstance(record, dict):
        return []
    return sorted(set(record) - set(spec.get("fields", {})))
