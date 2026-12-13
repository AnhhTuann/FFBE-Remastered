"""V2.12A.1 effect-semantics research: cross-provider opcode evidence.

Correlates aEnigmatic ``effects_raw`` opcodes ``[t1,t2,effect_id,params]``
against DanUgore's decoded ``effects`` dictionaries. Both providers ship
the same underlying engine parameter arrays; DanUgore additionally ships
human-readable semantic keys. Where the *same ability id* and *identical
params array* line up, the semantic keys are cross-source evidence for
that opcode's meaning.

Output: content-local/reports/v2.12a.1/opcode_evidence.json
        + a proposed registry fragment (not auto-committed).

Nothing is fabricated: an opcode is only registered when the dominant
semantic signature is consistent across enough independent records.
"""

from __future__ import annotations

import json
import os
import sys
import zipfile
from collections import Counter, defaultdict

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, ROOT)

ARCH = os.path.join(ROOT, "content-local", "archives")
OUT_DIR = os.path.join(ROOT, "content-local", "reports", "v2.12a.1")

DU_FILES = ["gl_ability", "gl_monskills", "gl_magic",
            "jp_ability", "jp_monskills", "jp_magic"]
AE_FILES = {
    "aenigmatic-gl": ["skills_ability", "skills_passive",
                      "skills_magic", "monster_skills"],
    "aenigmatic-jp": ["skills_ability", "skills_passive",
                      "skills_magic", "monster_skills"],
}

# keys present in (almost) every danugore effect dict — timing/action
# plumbing, not effect semantics
_META_KEYS = {"params", "target_area", "target_side", "passive_id",
              "action_id", "effect_frame"}


def _load_zip_json(path: str) -> dict:
    """aEnigmatic/DanUgore '.zip' files are actually JSON text."""
    try:
        with open(path, "rb") as fh:
            head = fh.read(2)
        if head == b"PK":
            with zipfile.ZipFile(path) as z:
                name = z.namelist()[0]
                return json.loads(z.read(name))
        with open(path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, json.JSONDecodeError):
        with zipfile.ZipFile(path) as z:
            name = z.namelist()[0]
            return json.loads(z.read(name))


def load_danugore() -> dict:
    """id -> {region, effects:[semantic dicts], attacks, elements,...}"""
    out = {}
    for region in ("gl", "jp"):
        for base in DU_FILES:
            if not base.startswith(region):
                continue
            path = os.path.join(ARCH, "danugore", "ce7d98a",
                                f"{base}.zip")
            if not os.path.exists(path):
                continue
            data = _load_zip_json(path)
            for nid, rec in data.items():
                key = (region.upper(), str(nid))
                entry = out.setdefault(key, {"regions": set(),
                                             "effects": [],
                                             "attacks": [],
                                             "skill_type": None,
                                             "skill_category": None,
                                             "elements": []})
                entry["regions"].add(region.upper())
                for e in rec.get("effects") or []:
                    if isinstance(e, dict):
                        entry["effects"].append(e)
                for a in rec.get("attacks") or []:
                    if isinstance(a, dict):
                        entry["attacks"].append(a)
                if rec.get("skill_type"):
                    entry["skill_type"] = rec["skill_type"]
                if rec.get("skill_category"):
                    entry["skill_category"] = rec["skill_category"]
                if rec.get("elements"):
                    entry["elements"] = rec["elements"]
    return out


def load_aenigmatic() -> dict:
    """(provider, region, native_id) -> record with effects_raw/texts."""
    out = {}
    for prov, files in AE_FILES.items():
        region = prov.rsplit("-", 1)[-1].upper()
        rev_dir = os.path.join(ARCH, prov)
        rev = sorted(os.listdir(rev_dir))[-1]
        for base in files:
            path = os.path.join(rev_dir, rev, f"{base}.zip")
            if not os.path.exists(path):
                continue
            data = _load_zip_json(path)
            for nid, rec in data.items():
                key = (prov, region, str(nid))
                prev = out.get(key)
                effs = rec.get("effects_raw") or []
                texts = rec.get("effects") or []
                if prev is None:
                    out[key] = {"effects_raw": effs, "texts": texts,
                                "attack_count": rec.get("attack_count"),
                                "attack_damage": rec.get("attack_damage"),
                                "attack_frames": rec.get("attack_frames"),
                                "element_inflict": rec.get(
                                    "element_inflict"),
                                "damage_type": rec.get("damage_type"),
                                "move_type": rec.get("move_type"),
                                "attack_type": rec.get("attack_type"),
                                "cost": rec.get("cost"),
                                "name": rec.get("name")}
                else:
                    # same id in multiple datasets (ability+magic):
                    # merge raw lists, keep first text set
                    prev["effects_raw"] = prev["effects_raw"] + effs
                    if not prev["texts"] and texts:
                        prev["texts"] = texts
    return out


def _sem_signature(effect: dict) -> tuple:
    """Sorted semantic keys of a danugore effect dict."""
    return tuple(sorted(k for k in effect if k not in _META_KEYS))


def _params(effect: dict):
    p = effect.get("params")
    return json.dumps(p, sort_keys=True) if p is not None else None


def correlate() -> dict:
    du = load_danugore()
    ae = load_aenigmatic()
    # index danugore by (region, native_id)
    du_by_region_id = {}
    for (region, nid), e in du.items():
        du_by_region_id.setdefault((region, nid), []).append(e)

    # opcode -> Counter of semantic signatures (params-matched only)
    opcode_evidence = defaultdict(Counter)
    opcode_any = defaultdict(Counter)   # eid-only fallback stats
    param_shape = defaultdict(Counter)
    tgt = defaultdict(Counter)          # opcode -> (side,area) counts
    matched_records = 0
    unmatched_records = 0

    for (prov, region, nid), arec in ae.items():
        du_entries = du_by_region_id.get((region, nid))
        if not du_entries:
            unmatched_records += 1
            continue
        du_effects = [e for ent in du_entries for e in ent["effects"]]
        if not du_effects:
            unmatched_records += 1
            continue
        du_params = Counter(_params(e) for e in du_effects)
        matched = False
        for entry in arec["effects_raw"] or []:
            if not (isinstance(entry, list) and len(entry) >= 4):
                continue
            t1, t2, eid = entry[0], entry[1], entry[2]
            params = entry[3] if isinstance(entry[3], list) else entry[3:]
            pkey = json.dumps(params, sort_keys=True)
            if du_params.get(pkey):
                matched = True
                # find all du effects with these params -> signatures
                sigs = Counter(
                    _sem_signature(e) for e in du_effects
                    if _params(e) == pkey)
                for sig, cnt in sigs.items():
                    opcode_evidence[f"{t1},{t2},{eid}"][sig] += cnt
                for e in du_effects:
                    if _params(e) == pkey:
                        tgt[(f"{t1},{t2},{eid}")][
                            (e.get("target_side"),
                             e.get("target_area"))] += 1
                param_shape[f"{t1},{t2},{eid}"][len(params)
                            if isinstance(params, list) else -1] += 1
            else:
                # eid-level evidence: any du effect on same ability
                sigs = Counter(_sem_signature(e) for e in du_effects)
                for sig, cnt in sigs.most_common(3):
                    opcode_any[f"{t1},{t2},{eid}"][sig] += cnt
        if matched:
            matched_records += 1

    # finalize: dominant signature per opcode
    registry_draft = {}
    for key, counter in opcode_evidence.items():
        sig, cnt = counter.most_common(1)[0]
        total = sum(counter.values())
        purity = cnt / total if total else 0
        tgt_pair = tgt[key].most_common(1)[0][0] if tgt.get(key) else None
        registry_draft[key] = {
            "semantics": list(sig),
            "status": ("decoded" if purity >= 0.9 and cnt >= 20
                       else "candidate" if purity >= 0.7 and cnt >= 10
                       else "provisional"),
            "target_hint": ({"side": tgt_pair[0], "area": tgt_pair[1]}
                            if tgt_pair and tgt_pair != (None, None)
                            else None),
            "confidence": ("VERIFIED_CROSS_SOURCE" if purity >= 0.9
                           and cnt >= 20 else
                           "COMMUNITY_DERIVED" if purity >= 0.7
                           and cnt >= 10 else "PROVISIONAL"),
            "evidence": {"method": "params+ability_id match vs "
                                  "danugore decoded effects",
                         "providers": ["aenigmatic-gl/jp",
                                       "danugore-gl/jp"],
                         "matched_occurrences": cnt,
                         "total_occurrences": total,
                         "purity": round(purity, 4),
                         "alt_signatures": [
                             {"semantics": list(s), "count": c}
                             for s, c in counter.most_common(4)[1:]]},
        }
    return {
        "matched_ability_records": matched_records,
        "unmatched_ability_records": unmatched_records,
        "opcodes_with_params_evidence": len(registry_draft),
        "registry_draft": registry_draft,
        "opcode_any_eid_only": {
            k: [{"semantics": list(s), "count": c}
                for s, c in v.most_common(5)]
            for k, v in opcode_any.items()},
    }


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    result = correlate()
    out = os.path.join(OUT_DIR, "opcode_evidence.json")
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(result, fh, indent=2, sort_keys=True)
        fh.write("\n")
    print(json.dumps({k: v for k, v in result.items()
                      if k != "registry_draft" and
                      k != "opcode_any_eid_only"}, indent=2))
    print("opcodes with params evidence:",
          result["opcodes_with_params_evidence"])
    print("wrote", out)


if __name__ == "__main__":
    main()
