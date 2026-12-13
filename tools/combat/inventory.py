"""V2.12A source inventory: exact counts/provenance over normalized data."""

from __future__ import annotations

import gzip
import json
import os
import sys
from collections import Counter

sys.path.insert(0, os.path.abspath(os.path.join(
    os.path.dirname(__file__), "..", "..")))

from tools.combat import schema as cs

COMBAT_ENTITY_DIRS = sorted(cs.ENTITY_MAP.keys())


def inventory(norm_dir: str) -> dict:
    """Count records per normalized entity dir, provider, region,
    record_class. Only combat-relevant dirs are counted in detail;
    others are tallied as non-combat."""
    per_entity = {}
    noncombat = Counter()
    providers = Counter()
    regions = Counter()
    classes = Counter()
    revisions = Counter()
    total = 0
    for ent in sorted(os.listdir(norm_dir)):
        ed = os.path.join(norm_dir, ent)
        if not os.path.isdir(ed) or ent == "quarantine":
            continue
        is_combat = ent in cs.ENTITY_MAP
        ecount = 0
        for fn in sorted(os.listdir(ed)):
            if not fn.endswith(".jsonl.gz"):
                continue
            with gzip.open(os.path.join(ed, fn), "rt",
                           encoding="utf-8") as fh:
                for line in fh:
                    if not line.strip():
                        continue
                    total += 1
                    ecount += 1
                    if not is_combat:
                        noncombat[ent] += 1
                        continue
                    try:
                        r = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    rec = r.get("record", r)
                    prov = rec.get("provenance") or r.get("provenance") or {}
                    providers[prov.get("provider", "?")] += 1
                    regions[r.get("region", "?")] += 1
                    classes[r.get("record_class", "?")] += 1
                    revisions[str(prov.get("revision", "?"))] += 1
        if is_combat:
            per_entity[ent] = {
                "records": ecount,
                "combat_entity": cs.ENTITY_MAP[ent],
            }
        else:
            per_entity[ent] = {"records": ecount,
                               "combat_entity": None}
    return {
        "schema_version": cs.COMBAT_SCHEMA_VERSION,
        "normalized_dir": os.path.abspath(norm_dir),
        "total_normalized_records": total,
        "combat_relevant_records": sum(
            v["records"] for k, v in per_entity.items()
            if v["combat_entity"]),
        "per_entity": per_entity,
        "providers": dict(providers.most_common()),
        "regions": dict(regions.most_common()),
        "record_classes": dict(classes.most_common()),
        "revisions": dict(revisions.most_common(20)),
        "noncombat_entities": dict(noncombat.most_common()),
    }


def write_inventory(inv: dict, path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(inv, fh, indent=2, sort_keys=True)
        fh.write("\n")
