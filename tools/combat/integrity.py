"""V2.12A referential integrity validation + quarantine.

Validates canonical combat output WITHOUT repairing anything:
- schema validation per record
- duplicate ids within an entity file
- referential integrity for known reference fields
- GL/JP regional collision report (same kind+native_id, different
  region — expected, reported not merged)
- hit-sequence consistency flags
- unknown/unsupported opcode accounting

Records that fail hard validation (schema errors, duplicate ids) are
written to ``quarantine/<entity>.jsonl`` with reasons; soft issues are
reported as flags. Original data is never modified.
"""

from __future__ import annotations

import json
import os
import re

from tools.combat import schema as cs

_ID_RE = re.compile(r"^([a-z_]+):([A-Z]+):(.+)@([a-z0-9_\-]+)$")

# combat field -> referenced entity kind (for ref existence checks)
_REF_FIELDS = {
    "unit_ref": "unit", "form_ref": "unitform", "leader_skill_ref":
    "leaderskill", "skill_ref": "ability", "ability_ref": "ability",
    "skillset_refs": "enemyskill", "effect_refs": "effect",
    "level_refs": "limitburst", "limitburst_ref": "limitburst",
    "forms": "unitform",
    "granted_effects": None, "passive_effects": None,
    "abilities": "ability", "skills": "ability",
    "brave_shift_ref": "braveshift",
}


def _load_entity(path: str):
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line:
                yield json.loads(line)


def _id_parts(rid: str):
    m = _ID_RE.match(rid or "")
    if not m:
        return None
    return m.group(1), m.group(2), m.group(3), m.group(4)


def validate_output(canon_dir: str, quarantine_dir: str) -> dict:
    """Validate all canonical files; returns report dict."""
    os.makedirs(quarantine_dir, exist_ok=True)
    report = {
        "schema_version": cs.COMBAT_SCHEMA_VERSION,
        "files": {}, "records": 0, "schema_errors": 0,
        "duplicate_ids": 0, "missing_refs": 0, "dangling_ref_samples": [],
        "regional_collisions": {}, "hit_inconsistencies": 0,
        "unknown_opcode_records": 0, "unknown_opcode_kinds": {},
        "quarantined": 0, "soft_flags": {},
        "collapsed_row_records": 0,
        "dangling_classification": {},
    }

    # pass 1: index all ids per entity-kind
    id_index = {}   # kind -> set(native_id) ; and full ids set
    all_ids = set()
    entity_files = sorted(f for f in os.listdir(canon_dir)
                          if f.endswith(".jsonl"))
    file_records = {}
    for fn in entity_files:
        recs = list(_load_entity(os.path.join(canon_dir, fn)))
        file_records[fn] = recs
        for r in recs:
            rid = r.get("id", "")
            all_ids.add(rid)
            parts = _id_parts(rid)
            if parts:
                kind, region, nid, form = parts
                id_index.setdefault(kind, {}).setdefault(
                    region, set()).add(nid)
                id_index[kind].setdefault("*", set()).add(
                    f"{region}:{nid}@{form}")
    report["unique_ids"] = len(all_ids)

    # regional collisions: same kind+native_id present in >1 region
    for kind, regions in id_index.items():
        by_native = {}
        for region, nids in regions.items():
            if region == "*":
                continue
            for nid in nids:
                by_native.setdefault(nid, set()).add(region)
        collisions = {nid: sorted(rs) for nid, rs in by_native.items()
                      if len(rs) > 1}
        if collisions:
            report["regional_collisions"][kind] = {
                "count": len(collisions),
                "samples": dict(list(collisions.items())[:10])}

    # pass 2: per-record validation
    for fn, recs in file_records.items():
        entity = fn[:-6]  # strip .jsonl
        seen = set()
        qpath = os.path.join(quarantine_dir, fn)
        qcount = 0
        qf = None
        fstats = {"records": len(recs), "schema_errors": 0,
                  "duplicate_ids": 0, "missing_refs": 0,
                  "hit_inconsistencies": 0, "quarantined": 0}
        for r in recs:
            report["records"] += 1
            rid = r.get("id", "<no-id>")
            if "__row" in rid or "__line" in rid:
                report["collapsed_row_records"] += 1
            hard = []
            soft = []
            # schema
            for e in cs.validate_record(entity, r):
                hard.append(f"schema: {e}")
            # duplicate id
            if rid in seen:
                hard.append("duplicate id in entity file")
                fstats["duplicate_ids"] += 1
                report["duplicate_ids"] += 1
            seen.add(rid)
            # refs
            combat = r.get("combat") or {}
            for field, kind in _REF_FIELDS.items():
                val = combat.get(field)
                vals = val if isinstance(val, list) else [val]
                for v in vals:
                    if not isinstance(v, str) or ":" not in v:
                        continue
                    vp = _id_parts(v)
                    if not vp:
                        soft.append(f"unparseable ref {v!r} in {field}")
                        continue
                    vkind, vregion, vnid, vform = vp
                    if vkind != kind:
                        soft.append(
                            f"{field} kind mismatch: {vkind} != {kind}")
                        continue
                    # existence: any region? prefer same region
                    exists = vnid in id_index.get(kind, {}).get(
                        vregion, set()) or vnid in id_index.get(
                        kind, {}).get("*", set())
                    if not exists:
                        fstats["missing_refs"] += 1
                        report["missing_refs"] += 1
                        # classify cause
                        kind_regions = id_index.get(kind, {})
                        if not kind_regions or kind_regions == {"*"}:
                            cause = "target_kind_absent"
                        else:
                            anywhere = any(
                                vnid in s for r, s in
                                kind_regions.items() if r != "*")
                            cause = ("region_gap" if anywhere
                                     else "native_id_absent")
                        ref_prov = (r.get("provenance") or {}).get(
                            "provider", "?")
                        ref_region = r.get("region", "?")
                        ref_class = r.get("record_class", "?")
                        ck = f"{entity}|{kind}|{cause}"
                        report["dangling_classification"][ck] = \
                            report["dangling_classification"].get(
                                ck, 0) + 1
                        dk = "|".join(str(x) for x in
                                      (ref_class, ref_prov, ref_region,
                                       entity, kind, cause))
                        dd = report.setdefault("dangling_detail", {})
                        dd[dk] = dd.get(dk, 0) + 1
                        if len(report["dangling_ref_samples"]) < 50:
                            report["dangling_ref_samples"].append(
                                {"id": rid, "field": field, "ref": v,
                                 "cause": cause})
                        soft.append(f"dangling ref {v}")
            # $unresolved markers in combat (soft)
            def _scan_unres(obj, path=""):
                if isinstance(obj, dict):
                    if "$unresolved" in obj:
                        soft.append(f"unresolved {path}: "
                                    f"{obj['$unresolved']}")
                    else:
                        for k, v in obj.items():
                            _scan_unres(v, f"{path}.{k}")
                elif isinstance(obj, list):
                    for i, v in enumerate(obj):
                        _scan_unres(v, f"{path}[{i}]")
            _scan_unres(combat, "combat")
            # hit sequence consistency
            dmg = combat.get("damage") or {}
            hs = dmg.get("hit_sequence") or {}
            cons = hs.get("consistency") or {}
            lens = {k: v for k, v in cons.items() if v is not None}
            if len(set(lens.values())) > 1:
                fstats["hit_inconsistencies"] += 1
                report["hit_inconsistencies"] += 1
                soft.append("hit sequence length mismatch: "
                            + json.dumps(lens, sort_keys=True))
            # unknown opcodes
            dec = r.get("decoder") or {}
            fx = dec.get("effects") or {}
            unk = fx.get("unknown_opcodes") or []
            if unk:
                report["unknown_opcode_records"] += 1
                for k in unk:
                    kk = f"{entity}:{k}"
                    report["unknown_opcode_kinds"][kk] = \
                        report["unknown_opcode_kinds"].get(kk, 0) + 1
            # soft flags aggregate
            for s in soft:
                key = s.split(":")[0].split(" ")[0]
                report["soft_flags"][key] = \
                    report["soft_flags"].get(key, 0) + 1
            if hard:
                fstats["quarantined"] += 1
                report["quarantined"] += 1
                if qf is None:
                    qf = open(qpath, "w", encoding="utf-8")
                qf.write(json.dumps(
                    {"id": rid, "entity": entity, "reasons": hard,
                     "soft_flags": soft[:20]},
                    sort_keys=True, ensure_ascii=False) + "\n")
        if qf is not None:
            qf.close()
        fstats["schema_errors"] = sum(
            1 for r in recs for _ in cs.validate_record(entity, r))
        report["schema_errors"] += fstats["schema_errors"]
        report["files"][fn] = fstats
    report["unknown_opcode_kinds"] = dict(
        sorted(report["unknown_opcode_kinds"].items(),
               key=lambda kv: -kv[1])[:200])
    return report


def write_report(report: dict, path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2, sort_keys=True)
        fh.write("\n")
