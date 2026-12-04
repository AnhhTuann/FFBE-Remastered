"""Source mapping contract registry (V2.07-extensible).

Contracts live at data/canonical/mappings/<provider>.json.
Each contract: {provider, revision, datasets: {name: {path, region,
fields: [{native, canonical, transform, confidence, limitations}]}}}
Only confirmed-present datasets/tables may be declared.
"""

from __future__ import annotations

import json
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MAP_DIR = os.path.join(ROOT, "data", "canonical", "mappings")

CONFIDENCES = {"VERIFIED", "PARTIAL", "UNVERIFIED"}
CLASSES = {"original_shipped", "community_interpretation",
           "offline_modification", "authored_extension"}


def contract_paths():
    if not os.path.isdir(MAP_DIR):
        return []
    return sorted(os.path.join(MAP_DIR, f)
                  for f in os.listdir(MAP_DIR) if f.endswith(".json"))


def load_contract(path):
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def validate_contract(contract: dict) -> list[str]:
    errors = []
    for field in ("provider", "revision", "datasets"):
        if field not in contract:
            errors.append(f"missing '{field}'")
    for ds_name, ds in (contract.get("datasets") or {}).items():
        if "path" not in ds or "region" not in ds:
            errors.append(f"{ds_name}: missing path/region")
        for i, f in enumerate(ds.get("fields", [])):
            for req in ("native", "canonical"):
                if req not in f:
                    errors.append(f"{ds_name}.fields[{i}]: missing {req}")
            if f.get("confidence") not in CONFIDENCES:
                errors.append(
                    f"{ds_name}.fields[{i}]: bad confidence "
                    f"{f.get('confidence')!r}")
            if f.get("class") not in CLASSES:
                errors.append(
                    f"{ds_name}.fields[{i}]: bad class "
                    f"{f.get('class')!r}")
    return errors


def all_contracts():
    for p in contract_paths():
        yield p, load_contract(p)
