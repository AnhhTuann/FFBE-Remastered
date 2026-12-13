"""V2.12A.1 engine-ready combat profile.

Builds a validated, engine-consumable subset of the canonical combat
catalog. The complete catalog (incl. research/opaque records) is
untouched; this profile ADDS an ``engine`` block to each emitted record
and writes only eligible records to ``content-local/combat/engine/``.

Eligibility (all must hold):
- record_class == "canonical" (research records are never executable)
- decoder.status != "opaque_preserved"
- no ``$unresolved`` markers in combat payload
- every reference in known ref fields resolves to an emitted record id

Records that fail are NOT written to engine files; their rejection
reasons are counted in ``engine/summary.json`` and per-record reasons
are preserved for eligible-adjacent diagnostics via
``engine/rejections.jsonl`` (id + reasons only, capped).
"""

from __future__ import annotations

import json
import os
import re
import sys
from collections import Counter

sys.path.insert(0, os.path.abspath(os.path.join(
    os.path.dirname(__file__), "..", "..")))

from tools.combat import schema as cs

_ID_RE = re.compile(r"^([a-z_]+):([A-Z]+):(.+)@([a-z0-9_\-]+)$")

_REF_FIELDS = {
    "unit_ref", "form_ref", "leader_skill_ref", "skill_ref",
    "ability_ref", "limitburst_ref", "brave_shift_ref",
    "skillset_refs", "effect_refs", "level_refs", "forms",
    "granted_effects", "passive_effects", "abilities", "skills",
    "skill_refs",
}

# expected combat fields per entity for completeness scoring
_EXPECTED = {
    "CombatUnit": ["rarity"],
    "CombatUnitForm": ["unit_ref", "form_kind"],
    "CombatStats": ["form_ref"],
    "CombatAbility": ["kind"],
    "CombatPassive": ["trigger"],
    "CombatLimitBurst": ["unit_ref"],
    "CombatEffect": [],
    "CombatChainFamily": [],
    "CombatEnemy": ["skillset_refs"],
    "CombatAIAction": [],
    "CombatModifier": ["modifier_kind"],
    "CombatFieldEffect": [],
}


def _iter_jsonl(path):
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line:
                yield json.loads(line)


def _scan_unresolved(obj, path="combat") -> list[str]:
    out = []
    if isinstance(obj, dict):
        if "$unresolved" in obj:
            out.append(f"{path}:{obj['$unresolved']}")
        else:
            for k, v in obj.items():
                out.extend(_scan_unresolved(v, f"{path}.{k}"))
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            out.extend(_scan_unresolved(v, f"{path}[{i}]"))
    return out


def _refs(combat: dict):
    for k in _REF_FIELDS:
        v = combat.get(k)
        if isinstance(v, str):
            yield k, v
        elif isinstance(v, list):
            for x in v:
                if isinstance(x, str):
                    yield k, x


def _supported_mechanics(rec: dict) -> dict:
    """Flatten decoded effect semantics + unsupported opcodes."""
    dec = (rec.get("decoder") or {}).get("effects") or {}
    sem = Counter()
    conf = Counter()
    unknown = list(dec.get("unknown_opcodes") or [])
    for e in dec.get("effects") or []:
        for s in e.get("semantics") or []:
            sem[s] += 1
        c = e.get("confidence", "UNKNOWN")
        conf[c] += 1
    return {
        "mechanics": sorted(sem),
        "mechanic_counts": dict(sem.most_common(50)),
        "confidence_histogram": dict(conf),
        "unknown_opcodes": sorted(set(unknown)),
        "unknown_opcode_count": len(set(unknown)),
    }


def evaluate(rec: dict, id_set: set) -> tuple[bool, list[str], dict]:
    """Return (eligible, reasons, engine_block)."""
    reasons = []
    entity = rec.get("entity", "?")
    combat = rec.get("combat") or {}
    decoder = rec.get("decoder") or {}

    if rec.get("record_class") != "canonical":
        reasons.append("research_class")
    if decoder.get("status") == "opaque_preserved":
        reasons.append("opaque_decoder")
    unres = _scan_unresolved(combat)
    if unres:
        reasons.append(f"unresolved_fields:{len(unres)}")
    dangling = []
    for field, ref in _refs(combat):
        m = _ID_RE.match(ref)
        if not m:
            dangling.append(f"{field}:{ref}")
            continue
        if ref not in id_set:
            dangling.append(f"{field}:{ref}")
    if dangling:
        reasons.append(f"dangling_refs:{len(dangling)}")

    # completeness
    expected = _EXPECTED.get(entity, [])
    present = sum(1 for k in expected if combat.get(k) is not None)
    completeness = round(present / len(expected), 3) if expected else 1.0

    engine = {
        "eligible": not reasons,
        "rejection_reasons": reasons,
        "completeness": completeness,
        "decode_status": decoder.get("status", "none"),
        "record_class": rec.get("record_class"),
        "provider": (rec.get("provenance") or {}).get("provider"),
        "region": rec.get("region"),
    }
    engine.update(_supported_mechanics(rec))
    return not reasons, reasons, engine


def build(canon_dir: str, engine_dir: str,
          rejection_cap: int = 200000) -> dict:
    os.makedirs(engine_dir, exist_ok=True)
    # pass 1: id universe
    id_set = set()
    files = sorted(f for f in os.listdir(canon_dir)
                   if f.endswith(".jsonl"))
    for fn in files:
        for r in _iter_jsonl(os.path.join(canon_dir, fn)):
            id_set.add(r.get("id"))

    stats = Counter()
    per_entity = {}
    handles = {}
    rej_f = open(os.path.join(engine_dir, "rejections.jsonl"), "w",
                 encoding="utf-8")
    rej_count = 0
    # coverage: opcode -> {occurrences, providers, regions, confidences}
    opcode_cov = {}
    entity_kind_cov = Counter()
    try:
        for fn in files:
            entity = fn[:-6]
            out_path = os.path.join(engine_dir, fn)
            h = open(out_path, "w", encoding="utf-8")
            handles[fn] = h
            ent_stats = Counter()
            for rec in _iter_jsonl(os.path.join(canon_dir, fn)):
                stats["records"] += 1
                prov = (rec.get("provenance") or {}).get(
                    "provider", "?")
                region = rec.get("region", "?")
                dec_eff = ((rec.get("decoder") or {})
                           .get("effects") or {})
                for e in dec_eff.get("effects") or []:
                    ok_ = e.get("opcode_key")
                    if not ok_:
                        continue
                    oc = opcode_cov.setdefault(ok_, {
                        "occurrences": 0, "providers": Counter(),
                        "regions": Counter(), "confidences": Counter(),
                        "semantics": e.get("semantics") or []})
                    oc["occurrences"] += 1
                    oc["providers"][prov] += 1
                    oc["regions"][region] += 1
                    oc["confidences"][e.get("confidence", "UNKNOWN")] += 1
                for u in dec_eff.get("unknown_opcodes") or []:
                    entity_kind_cov[f"{entity}:{u}"] += 1
                ok, reasons, engine = evaluate(rec, id_set)
                rec["engine"] = engine
                ent_stats["records"] += 1
                if ok:
                    stats["eligible"] += 1
                    ent_stats["eligible"] += 1
                    h.write(json.dumps(rec, sort_keys=True,
                                       separators=(",", ":"),
                                       ensure_ascii=False) + "\n")
                else:
                    ent_stats["rejected"] += 1
                    for r_ in reasons:
                        ent_stats[f"reason:{r_.split(':')[0]}"] += 1
                        stats[f"reason:{r_.split(':')[0]}"] += 1
                    if rej_count < rejection_cap:
                        rej_f.write(json.dumps(
                            {"id": rec.get("id"), "entity": entity,
                             "reasons": reasons},
                            sort_keys=True) + "\n")
                        rej_count += 1
            per_entity[entity] = dict(ent_stats)
    finally:
        for h in handles.values():
            h.close()
        rej_f.close()

    coverage = {
        "unique_opcode_triples": len(opcode_cov),
        "total_opcode_occurrences": sum(
            v["occurrences"] for v in opcode_cov.values()),
        "opcodes": {k: {
            "occurrences": v["occurrences"],
            "providers": dict(v["providers"].most_common()),
            "regions": dict(v["regions"].most_common()),
            "confidences": dict(v["confidences"].most_common()),
            "semantics": v["semantics"][:8],
        } for k, v in sorted(
            opcode_cov.items(),
            key=lambda kv: -kv[1]["occurrences"])},
        "unregistered_opcode_records_top": dict(
            entity_kind_cov.most_common(300)),
    }
    with open(os.path.join(engine_dir, "coverage.json"), "w",
              encoding="utf-8") as fh:
        json.dump(coverage, fh, indent=1, sort_keys=True)
        fh.write("\n")

    summary = {
        "schema_version": cs.COMBAT_SCHEMA_VERSION,
        "records": stats["records"],
        "eligible": stats["eligible"],
        "rejected": stats["records"] - stats["eligible"],
        "rejection_reasons": {k[7:]: v for k, v in stats.items()
                              if k.startswith("reason:")},
        "per_entity": per_entity,
        "id_universe": len(id_set),
    }
    with open(os.path.join(engine_dir, "summary.json"), "w",
              encoding="utf-8") as fh:
        json.dump(summary, fh, indent=2, sort_keys=True)
        fh.write("\n")
    return summary
