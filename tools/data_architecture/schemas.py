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
    "strlist": lambda v: isinstance(v, list) and all(isinstance(x, str) for x in v),
    "obj": lambda v: isinstance(v, dict),
    "any": lambda v: True,
}


def _valid_id(v) -> bool:
    if not isinstance(v, str):
        return False
    if v.startswith("custom_"):
        return True
    try:
        import identity as _ident
        return _ident.parse(v) is not None
    except ImportError:
        return ":" in v and "@" in v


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
            if req:
                errors.append(
                    f"{entity}.{name}: required field is $unresolved")
            continue  # explicit unresolved marker legal for optional
        ftype = fspec.get("type", "any")
        if ftype not in _TYPE_CHECKS and not ftype.startswith("enum"):
            errors.append(f"{entity}.{name}: unknown schema type "
                          f"{ftype!r}")
            continue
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
            continue
        if ftype == "id" and not _valid_id(val):
            errors.append(f"{entity}.{name}: invalid identity {val!r}")
        if ftype == "idlist":
            bad = [x for x in val if not _valid_id(x)]
            if bad:
                errors.append(
                    f"{entity}.{name}: {len(bad)} invalid id refs "
                    f"e.g. {bad[0]!r}")
    return errors


def unknown_fields(entity: str, record: dict, schema: dict) -> list[str]:
    spec = schema.get("entities", {}).get(entity)
    if spec is None or not isinstance(record, dict):
        return []
    return sorted(set(record) - set(spec.get("fields", {})))


def validate_domain(entity: str, record: dict) -> list[str]:
    """Domain-specific semantic checks beyond field types."""
    errors = []
    if entity == "ratetable" and isinstance(record, dict):
        entries = record.get("entries")
        if isinstance(entries, dict):
            for k, w in entries.items():
                if not isinstance(w, (int, float)) or isinstance(w, bool) \
                        or w < 0 or w != w or w == float("inf"):
                    errors.append(f"ratetable.entries[{k!r}]: bad weight {w!r}")
            total = record.get("total")
            if isinstance(total, (int, float)) and not isinstance(total, bool):
                s = sum(v for v in entries.values()
                        if isinstance(v, (int, float)) and not isinstance(v, bool))
                if abs(s - total) > 1e-9:
                    errors.append(
                        f"ratetable.total {total} != sum(entries) {s}")
    if entity == "currency" and isinstance(record, dict):
        cap = record.get("cap")
        if cap is not None and (not isinstance(cap, (int, float))
                                or isinstance(cap, bool) or cap < 0):
            errors.append(f"currency.cap: bad value {cap!r}")
    return errors
