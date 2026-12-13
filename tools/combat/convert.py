"""V2.12A conversion pipeline: normalized records -> canonical combat.

Reads ``content-local/normalized/<entity>/*.jsonl.gz`` and emits typed
canonical combat records to ``content-local/combat/canonical/``.

Guarantees:
- deterministic output (sorted iteration, sorted-key JSON)
- full ``native_fields`` preservation
- GL/JP identities never merged (region is part of the canonical id)
- unknown effect opcodes preserved, never treated as no-ops
- missing values stay absent (never coerced to zero)
"""

from __future__ import annotations

import gzip
import hashlib
import json
import os
import re
import sys

sys.path.insert(0, os.path.abspath(os.path.join(
    os.path.dirname(__file__), "..", "..")))

from tools.combat import effects as fx
from tools.combat import schema as cs

MAPPER_VERSION = "combat-1.0.0"

_NATIVE_OK = re.compile(r"[^A-Za-z0-9_\-\.]")


def _sanitize(nid) -> str:
    s = _NATIVE_OK.sub("_", str(nid))
    return s.strip("_") or "0"


def _cid(kind, region, nid, form="base") -> str:
    return f"{kind}:{region}:{_sanitize(nid)}@{form}"


def _u(reason: str) -> dict:
    return {"$unresolved": reason}


def _iter_normalized(norm_dir: str):
    """Yield (entity_dir, path, line_dict) for every normalized record."""
    for ent in sorted(os.listdir(norm_dir)):
        ed = os.path.join(norm_dir, ent)
        if not os.path.isdir(ed) or ent == "quarantine":
            continue
        for fn in sorted(os.listdir(ed)):
            if not fn.endswith(".jsonl.gz"):
                continue
            path = os.path.join(ed, fn)
            with gzip.open(path, "rt", encoding="utf-8") as fh:
                for line in fh:
                    line = line.strip()
                    if line:
                        yield ent, fn, json.loads(line)


def _prov(rec: dict) -> dict:
    p = dict(rec.get("provenance") or {})
    out = {
        "provider": p.get("provider", "unknown"),
        "revision": str(p.get("revision", "unknown")),
        "source": p.get("source", "unknown"),
        "record_class": rec.get("record_class", "canonical"),
        "original": bool(p.get("original", p.get("provider") != "elvlin")),
        "mapper": p.get("mapper"),
        "combat_mapper": MAPPER_VERSION,
    }
    # stable source-row index (elvlin ndjson) — needed for deterministic
    # composite ids of collapsed multi-row records
    for k in ("line", "table", "id_basis"):
        if p.get(k) is not None:
            out[k] = p[k]
    return out


def _native_id(region: str, rec_id: str) -> str:
    """Extract native id portion from 'kind:REGION:native@form'."""
    try:
        rest = rec_id.split(":", 2)[2]
        return rest.split("@", 1)[0]
    except (IndexError, AttributeError):
        return rec_id


def _form(rec_id: str) -> str:
    try:
        return rec_id.rsplit("@", 1)[1]
    except (IndexError, AttributeError):
        return "base"


def _source_ids(rec: dict, region: str) -> dict:
    out = {"region": region}
    nid = _native_id(region, rec.get("id", ""))
    out["native_id"] = nid
    nf_ids = rec.get("native_ids")
    if isinstance(nf_ids, dict) and nf_ids:
        out["native_ids"] = {str(k): str(v) for k, v in nf_ids.items()}
    else:
        out["native_ids"] = {region: nid}
    return out


def _decoder(status: str, decoded: dict | None = None,
             extra_unknown: list | None = None) -> dict:
    d = {"status": status, "mapper": MAPPER_VERSION}
    if decoded is not None:
        d["effects"] = decoded
    if extra_unknown:
        d["unknown_fields"] = sorted(set(extra_unknown))
    return d


def _wrap(entity: str, norm_rec: dict, combat: dict,
          decoder: dict | None = None) -> dict:
    rid = norm_rec.get("id", "")
    region = norm_rec.get("region") or (
        rid.split(":")[1] if rid.count(":") >= 2 else "UNKNOWN")
    nf = norm_rec.get("native_fields")
    if not isinstance(nf, dict):
        nf = {"value": nf}
    out = {
        "schema_version": cs.COMBAT_SCHEMA_VERSION,
        "entity": entity,
        "id": rid,
        "region": region,
        "record_class": norm_rec.get("record_class", "canonical"),
        "provenance": _prov(norm_rec),
        "source_ids": _source_ids(norm_rec, region),
        "combat": combat,
        "native_fields": nf,
    }
    if decoder is not None:
        out["decoder"] = decoder
    elif entity in ("CombatUnitForm", "CombatStats", "CombatEnemy",
                    "CombatAIAction", "CombatUnit"):
        out["decoder"] = {"status": "structural", "mapper": MAPPER_VERSION}
    return out


# ------------------------------------------------------------- combat payloads

def _unit(rec):
    nf = rec.get("native_fields") or {}
    c = {}
    if isinstance(rec.get("rarity"), int):
        c["rarity"] = rec["rarity"]
    for k in ("roles", "categories"):
        v = nf.get(k) or rec.get(k)
        if isinstance(v, list):
            c[k] = sorted(set(str(x) for x in v))
    forms = rec.get("forms")
    if isinstance(forms, list):
        c["forms"] = [f for f in forms if isinstance(f, str)]
    ls = nf.get("leader_skill_id")
    if ls is not None:
        region = rec.get("region", "GL")
        c["leader_skill_ref"] = _cid("leaderskill", region, ls)
    return c


def _unitform(rec):
    c = {}
    for k in ("unit_ref", "form_kind", "rarity"):
        if rec.get(k) is not None:
            c[k] = rec[k]
    for k in ("roles", "categories", "exp_pattern", "stat_pattern"):
        v = rec.get(k)
        if v is not None:
            c[k] = v
    so = rec.get("stats_override")
    if isinstance(so, dict):
        c["stats_override"] = so
    ls = rec.get("leader_skill")
    if isinstance(ls, str):
        c["leader_skill_ref"] = ls
    skills = rec.get("skills")
    if isinstance(skills, list):
        c["skill_refs"] = [s for s in skills if isinstance(s, str)]
    nf = rec.get("native_fields") or {}
    bs = nf.get("brave_shift_id") or nf.get("brave_shift")
    if bs is not None:
        region = rec.get("region", "GL")
        c["brave_shift_ref"] = _cid("braveshift", region, bs)
    lb = nf.get("limitburst_id")
    if lb is not None:
        region = rec.get("region", "GL")
        c["limitburst_ref"] = _cid("limitburst", region, lb)
    # basic-attack timing/damage fields on the form itself
    hs = _hit_sequence(nf)
    if hs:
        c["attack"] = {"hit_sequence": hs, "confidence": "PROVISIONAL"}
    return c


def _unitstats(rec):
    c = {}
    fr = rec.get("form_ref")
    if isinstance(fr, str):
        c["form_ref"] = fr
    sf = rec.get("source_fields")
    stats = {}
    if isinstance(sf, dict):
        for k, v in sf.items():
            if isinstance(v, list) and v and all(
                    isinstance(x, (int, float)) and not isinstance(x, bool)
                    for x in v):
                stats[str(k)] = {"values": v,
                                 "value_semantics": "raw_source_array"}
    if stats:
        c["stats"] = stats
    # top-level convenience fields emitted by danugore mapper
    for k in ("hp", "mp", "atk", "def", "mag", "spr"):
        if isinstance(rec.get(k), int):
            stats.setdefault(k.upper(), {"values": [rec[k]],
                                         "value_semantics": "base"})
    return c


def _hit_sequence(nf: dict) -> dict | None:
    """CombatHitSequence sub-object from attack_count/attack_damage/
    attack_frames/effect_frames. Semantics PROVISIONAL: array roles are
    structurally consistent but exact engine meaning is unverified."""
    ac = nf.get("attack_count")
    ad = nf.get("attack_damage")
    af = nf.get("attack_frames")
    ef = nf.get("effect_frames")
    if ac is None and ad is None and af is None:
        return None
    hs = {"confidence": "PROVISIONAL",
          "status": "structure_verified_semantics_provisional"}
    if isinstance(ac, int) and not isinstance(ac, bool):
        hs["hit_count"] = ac
        hs["attack_count_raw"] = ac
    elif isinstance(ac, list):
        hs["attack_count_raw"] = ac
        # attack_count entries are per-ability lists like [2] or [1,2]
        flat = [x for x in ac if isinstance(x, int)]
        if flat:
            hs["hit_count"] = flat[0] if len(flat) == 1 else flat
    if isinstance(ad, list):
        hs["attack_damage_raw"] = ad
    if isinstance(af, list):
        hs["attack_frames_raw"] = af
    if isinstance(ef, list):
        hs["effect_frames_raw"] = ef
    # consistency check (reported by integrity, not repaired here)
    hs["consistency"] = {
        "attack_count_len": len(ac) if isinstance(ac, list) else None,
        "attack_damage_len": len(ad) if isinstance(ad, list) else None,
        "attack_frames_len": len(af) if isinstance(af, list) else None,
    }
    return hs


def _damage_descriptor(rec: dict, nf: dict) -> dict:
    d = {}
    fam = rec.get("damage_family") or (
        str(nf.get("damage_type") or "").lower() or None)
    if fam:
        d["family"] = fam if fam != "none" else "none"
    for k in ("move_type", "motion_type", "attack_type",
              "element_inflict", "target_type", "target_count"):
        if nf.get(k) is not None:
            d[k] = nf[k]
    ei = rec.get("native_element_inflict")
    if ei is not None and "element_inflict" not in d:
        d["element_inflict"] = ei
    if isinstance(rec.get("multihit"), int):
        d["multihit"] = rec["multihit"]
    hs = _hit_sequence(nf)
    if hs:
        d["hit_sequence"] = hs
    return d


def _target_rule(nf: dict, rec: dict) -> dict | None:
    """CombatTargetRule — only emitted when source carries targeting
    fields; otherwise absent (missing != 'unknown enemy')."""
    keys = ("target_type", "target_count", "target_enemy",
            "target_ally", "target_self", "aoe")
    found = {k: nf[k] for k in keys if nf.get(k) is not None}
    rec_found = {k: rec[k] for k in keys if rec.get(k) is not None}
    if not found and not rec_found:
        return None
    merged = {**found, **rec_found}
    return {"confidence": "PROVISIONAL",
            "semantics": "field names observed in source; exact "
                         "targeting resolution unverified",
            "fields": merged}


def _ability(rec):
    nf = rec.get("native_fields") or {}
    c = {"kind": rec.get("kind", "active")}
    if isinstance(rec.get("mp_cost"), int):
        c["mp_cost"] = rec["mp_cost"]
    elif isinstance(nf.get("cost"), dict) and \
            isinstance(nf["cost"].get("MP"), int):
        c["mp_cost"] = nf["cost"]["MP"]
    dmg = _damage_descriptor(rec, nf)
    if dmg:
        c["damage"] = dmg
    tr = _target_rule(nf, rec)
    if tr:
        c["target_rule"] = tr
    # effect references vs human-readable texts: aEnigmatic datasets
    # differ — skills_* carry numeric effect ids, passives/field_effects
    # carry descriptive strings. Ids are ints or digit strings.
    eff_raw = nf.get("effects")
    eff_ids, texts = [], []
    if isinstance(eff_raw, list):
        for e in eff_raw:
            if isinstance(e, bool):
                continue
            if isinstance(e, int) or (isinstance(e, str) and e.isdigit()):
                eff_ids.append(e)
            elif isinstance(e, str):
                texts.append(e)
            elif isinstance(e, list):
                texts.extend(x for x in e if isinstance(x, str))
    region = rec.get("region", "GL")
    refs = sorted({_cid("effect", region, e) for e in eff_ids
                   if str(e) not in ("0",)})
    if refs:
        c["effect_refs"] = refs
    dec = fx.decode_effects_raw(nf.get("effects_raw"), texts=texts or None)
    status = ("decoded" if dec["unknown_opcodes"] == [] and
              dec["effect_count"] > 0 else
              "partial" if dec["effect_count"] > 0 else "none")
    if dec["effect_count"] == 0 and not nf.get("effects_raw"):
        status = "no_effects_raw"
    return c, _decoder(status, dec)


def _passive(rec):
    nf = rec.get("native_fields") or {}
    c = {"trigger": rec.get("trigger", "unknown")}
    # canon-3 mapped passive 'effects' text into bogus effect idrefs
    # (e.g. effect:GL:Increase_HP_by_10@base). Only numeric ids are real
    # references; text stays as decoder text_evidence.
    refs = []
    for e in (rec.get("effects") or []):
        if not isinstance(e, str):
            continue
        tail = e.rsplit(":", 2)[-1].split("@", 1)[0]
        if tail.isdigit():
            refs.append(e)
    if refs:
        c["effect_refs"] = sorted(set(refs))
    dec = fx.decode_effects_raw(nf.get("effects_raw"),
                                texts=nf.get("effects"))
    status = ("decoded" if not dec["unknown_opcodes"] and
              dec["effect_count"] else
              "partial" if dec["effect_count"] else "no_effects_raw")
    return c, _decoder(status, dec)


def _limitburst(rec):
    nf = rec.get("native_fields") or {}
    c = {}
    for k in ("unit_ref", "max_level"):
        if rec.get(k) is not None:
            c[k] = rec[k]
    if isinstance(rec.get("levels"), list):
        c["level_refs"] = [l for l in rec["levels"] if isinstance(l, str)]
    for k in ("name", "cost"):
        if nf.get(k) is not None:
            c[k] = nf[k]
    # elvlin limitburst rows may be keyed differently; preserve raw
    dec = fx.decode_effects_raw(nf.get("effects_raw"),
                                texts=nf.get("effects"))
    status = ("decoded" if dec["effect_count"] and
              not dec["unknown_opcodes"] else
              "partial" if dec["effect_count"] else
              "opaque_preserved" if rec.get("record_class") == "research"
              else "no_effects_raw")
    return c, _decoder(status, dec if dec["effect_count"] else None)


def _effect(rec, is_field=False):
    nf = rec.get("native_fields") or {}
    c = {}
    for k in ("duration", "code", "semantics", "name"):
        v = nf.get(k, rec.get(k))
        if v is not None:
            c[k] = v
    if is_field or "duration" in nf or "effects_raw" in nf:
        c["effect_class"] = "field"
    dec = fx.decode_effects_raw(nf.get("effects_raw"),
                                texts=nf.get("effects"))
    status = ("decoded" if dec["effect_count"] and
              not dec["unknown_opcodes"] else
              "partial" if dec["effect_count"] else
              "opaque_preserved" if rec.get("record_class") == "research"
              else "unmapped")
    if rec.get("record_class") == "research" and not nf.get("effects_raw"):
        status = "opaque_preserved"
    return c, _decoder(status, dec if dec["effect_count"] else None)


def _enemy(rec):
    c = {}
    refs = [s for s in (rec.get("skillsets") or []) if isinstance(s, str)]
    if refs:
        c["skillset_refs"] = sorted(set(refs))
    nf = rec.get("native_fields") or {}
    for k in ("name", "monster"):
        if nf.get(k):
            c[k] = nf[k]
    return c


def _aiaction(rec):
    c = {}
    nf = rec.get("native_fields") or {}
    sr = rec.get("skill_ref")
    if isinstance(sr, str):
        c["skill_ref"] = sr
    for k in ("priority", "name", "monster"):
        v = rec.get(k, nf.get(k))
        if v is not None:
            c[k] = v
    acts = nf.get("actions")
    if isinstance(acts, list):
        c["actions_raw"] = acts
    return c


def _chainfamily(rec):
    c = {"opaque": True}
    nf = rec.get("native_fields") or {}
    # elvlin F_CHAIN_FAMILY_MST fields are obfuscated tokens; keep raw.
    for k in ("name",):
        if isinstance(nf.get(k), str):
            c[k] = nf[k]
    return c, _decoder("opaque_preserved",
                       extra_unknown=sorted(nf.keys()))


def _modifier(rec, norm_entity: str):
    nf = rec.get("native_fields") or {}
    kind_map = {
        "braveshift": "brave_shift", "leaderskill": "leader_skill",
        "latentability": "latent_ability",
        "abilityenhancement": "ability_enhancement",
        "weapon": "equipment", "armor": "equipment",
        "accessory": "equipment", "equipment": "equipment",
        "materia": "materia", "visioncard": "vision_card",
        "esper": "esper", "esperboard": "esper_board",
    }
    c = {"modifier_kind": kind_map.get(norm_entity, "unknown")}
    for k in ("stats", "granted_effects", "passive_effects",
              "abilities", "skills", "duration", "cooldown"):
        v = rec.get(k)
        if v is not None:
            c[k] = v
    # equipment sub-type
    for k in ("equip_kind", "weapon_type", "slot", "hands", "variance"):
        if rec.get(k) is not None:
            c[k] = rec[k]
    if rec.get("item_kind"):
        c["item_kind"] = rec["item_kind"]
    dec = fx.decode_effects_raw(nf.get("effects_raw"),
                                texts=nf.get("effects"))
    status = ("opaque_preserved"
              if rec.get("record_class") == "research" and
              not dec["effect_count"] else
              "decoded" if dec["effect_count"] and
              not dec["unknown_opcodes"] else
              "partial" if dec["effect_count"] else "structural")
    return c, _decoder(status, dec if dec["effect_count"] else None)


def convert_record(norm_entity: str, norm_rec: dict):
    """Return canonical combat record dict, or None if not combat."""
    combat_entity = cs.ENTITY_MAP.get(norm_entity)
    if combat_entity is None:
        return None
    rec = norm_rec.get("record", norm_rec)
    rid = rec.get("id") or norm_rec.get("id")
    if not rid:
        return None
    # normalize: work on the inner record but keep outer provenance
    merged = dict(rec)
    merged.setdefault("region", norm_rec.get("region"))
    merged.setdefault("record_class", norm_rec.get("record_class"))
    merged.setdefault("provenance", norm_rec.get("provenance"))

    if combat_entity == "CombatUnit":
        return _wrap(combat_entity, merged, _unit(merged))
    if combat_entity == "CombatUnitForm":
        return _wrap(combat_entity, merged, _unitform(merged))
    if combat_entity == "CombatStats":
        return _wrap(combat_entity, merged, _unitstats(merged))
    if combat_entity == "CombatAbility":
        if merged.get("kind") == "enemy" or norm_entity == "enemyskill":
            c = {"kind": "enemy"}
            nf = merged.get("native_fields") or {}
            fam = nf.get("attack_type") or nf.get("damage_type")
            if fam:
                c["damage"] = {"family": str(fam).lower()}
            at = nf.get("attack_type")
            if at:
                c["damage"]["attack_type"] = at
            dec = fx.decode_effects_raw(nf.get("effects_raw"),
                                        texts=nf.get("effects"))
            st = ("decoded" if dec["effect_count"] and
                  not dec["unknown_opcodes"] else
                  "partial" if dec["effect_count"] else
                  "opaque_preserved"
                  if merged.get("record_class") == "research"
                  else "no_effects_raw")
            return _wrap(combat_entity, merged, c,
                         _decoder(st, dec if dec["effect_count"] else None))
        c, dec = _ability(merged)
        return _wrap(combat_entity, merged, c, dec)
    if combat_entity == "CombatPassive":
        c, dec = _passive(merged)
        return _wrap(combat_entity, merged, c, dec)
    if combat_entity == "CombatLimitBurst":
        c, dec = _limitburst(merged)
        return _wrap(combat_entity, merged, c, dec)
    if combat_entity == "CombatEffect":
        c, dec = _effect(merged, is_field=(norm_entity == "effect"))
        # field effects normalized under 'effect' from field_effects.zip
        # are distinguished by source path
        sp = (merged.get("provenance") or {}).get("source", "")
        if "field_effects" in sp:
            c["effect_class"] = "field"
        if norm_entity == "effectgroup":
            c["effect_class"] = "group"
        return _wrap(combat_entity, merged, c, dec)
    if combat_entity == "CombatChainFamily":
        c, dec = _chainfamily(merged)
        return _wrap(combat_entity, merged, c, dec)
    if combat_entity == "CombatEnemy":
        return _wrap(combat_entity, merged, _enemy(merged))
    if combat_entity == "CombatAIAction":
        return _wrap(combat_entity, merged, _aiaction(merged))
    if combat_entity == "CombatModifier":
        c, dec = _modifier(merged, norm_entity)
        return _wrap(combat_entity, merged, c, dec)
    if combat_entity == "CombatFieldEffect":
        c, dec = _effect(merged, is_field=True)
        return _wrap(combat_entity, merged, c, dec)
    return None


def _group_slug(provider: str, source_path: str) -> str:
    """Deterministic discriminator for a (provider, source) group."""
    prov = _NATIVE_OK.sub("_", str(provider)).strip("_").lower() or "p"
    base = os.path.basename(str(source_path))
    base = re.sub(r"\.[A-Za-z0-9]+$", "", base)
    src = _NATIVE_OK.sub("_", base).strip("_").lower() or "src"
    import hashlib
    h = hashlib.sha1(str(source_path).encode("utf-8")).hexdigest()[:6]
    return f"{prov}_{src}_{h}"


def _suffixed(rid: str, disc: str) -> str:
    """kind:REGION:nid@form -> kind:REGION:nid@form__disc"""
    if "@" in rid:
        head, _, form = rid.rpartition("@")
        return f"{head}@{form}__{disc}"
    return f"{rid}@x__{disc}"


def scan_collisions(norm_dir: str):
    """Pass A: collision groups + per-source-row group info.

    Returns ``(collisions, rowinfo)``:

    - ``collisions``: ``(combat_entity, record_id) -> [group,...]`` for
      ids emitted by >1 distinct ``(provider, source_path)`` group.
    - ``rowinfo``: ``(combat_entity, record_id, provider, source) ->
      {"count": n, "min_line": int|None}`` for EVERY record — used to
      give collapsed multi-row source records stable composite ids that
      do NOT depend on file traversal order.
    """
    groups = {}
    rowinfo = {}
    for ent, fn, line in _iter_normalized(norm_dir):
        ce = cs.ENTITY_MAP.get(ent)
        if ce is None:
            continue
        rec = line.get("record", line)
        rid = rec.get("id") or line.get("id")
        if not rid:
            continue
        prov = str(line.get("provider") or
                   (rec.get("provenance") or {}).get("provider", "?"))
        src = str(line.get("source_path") or
                  (rec.get("provenance") or {}).get("source", "?"))
        key = (ce, rid)
        groups.setdefault(key, set()).add((prov, src))
        rk = (ce, rid, prov, src)
        ln = (rec.get("provenance") or {}).get("line")
        ln = ln if isinstance(ln, int) and not isinstance(ln, bool) \
            else None
        ri = rowinfo.get(rk)
        inner = rec if isinstance(rec, dict) else {}
        content_hash = hashlib.sha1(json.dumps(
            inner, sort_keys=True, ensure_ascii=False,
            default=str).encode("utf-8")).hexdigest()[:8]
        if ri is None:
            rowinfo[rk] = {"count": 1, "min_line": ln, "hashes": set()}
            if ln is None:
                rowinfo[rk]["hashes"].add(content_hash)
        else:
            ri["count"] += 1
            if ln is not None and (ri["min_line"] is None
                                   or ln < ri["min_line"]):
                ri["min_line"] = ln
            if ln is None:
                ri["hashes"].add(content_hash)
    collisions = {}
    for key, gs in groups.items():
        if len(gs) > 1:
            ordered = sorted(gs)
            collisions[key] = [
                {"provider": p, "source": s, "slug": _group_slug(p, s)}
                for p, s in ordered]
    return collisions, rowinfo


def _assigned_id(rid: str, groups: list, provider: str,
                 source_path: str) -> str:
    """Resolve the canonical id for a record given collision groups."""
    pair = (provider, source_path)
    idx = None
    for i, g in enumerate(groups):
        if (g["provider"], g["source"]) == pair:
            idx = i
            break
    if idx is None:
        idx = 0  # shouldn't happen; deterministic fallback
    if idx == 0:
        return rid
    return _suffixed(rid, groups[idx]["slug"])


def _remap_ref(ref: str, referrer_provider: str, collisions: dict,
               kind_to_entity: dict) -> str:
    """Rewrite a reference id to its provider-disambiguated form."""
    if not isinstance(ref, str) or ":" not in ref:
        return ref
    try:
        kind = ref.split(":", 1)[0]
    except (IndexError, AttributeError):
        return ref
    ce = kind_to_entity.get(kind)
    if ce is None:
        return ref
    groups = collisions.get((ce, ref))
    if not groups:
        return ref
    # choose the group matching the referrer's provider; else first
    pick = next((g for g in groups if g["provider"] == referrer_provider),
                groups[0])
    idx = groups.index(pick)
    if idx == 0:
        return ref
    return _suffixed(ref, pick["slug"])


_REF_CONTAINER_KEYS = ("unit_ref", "form_ref", "leader_skill_ref",
                       "skill_ref", "ability_ref", "limitburst_ref",
                       "brave_shift_ref")
_REF_LIST_KEYS = ("skillset_refs", "effect_refs", "level_refs", "forms",
                  "granted_effects", "passive_effects", "abilities",
                  "skills", "skill_refs")


def _remap_combat_refs(combat: dict, provider: str,
                       collisions: dict, kind_to_entity: dict) -> None:
    for k in _REF_CONTAINER_KEYS:
        if k in combat:
            combat[k] = _remap_ref(combat[k], provider, collisions,
                                  kind_to_entity)
    for k in _REF_LIST_KEYS:
        v = combat.get(k)
        if isinstance(v, list):
            combat[k] = [_remap_ref(x, provider, collisions,
                                    kind_to_entity) for x in v]


def _lb_level_items(nf: dict):
    """Extract (level_number, raw_level_data) pairs from a limitburst
    native payload. Supports dict {level: data} and list forms
    (index+1 = level). Returns [] when absent."""
    levels = nf.get("levels")
    items = []
    if isinstance(levels, dict):
        for k, v in levels.items():
            try:
                items.append((int(k), v))
            except (TypeError, ValueError):
                continue
        items.sort(key=lambda t: t[0])
    elif isinstance(levels, list):
        for i, v in enumerate(levels):
            items.append((i + 1, v))
    return items


def _level_variant_id(parent_id: str, level: int) -> str:
    """limitburst:GL:X@base__slug -> ...@base__slug_lv5"""
    if "@" in parent_id:
        head, _, form = parent_id.rpartition("@")
        return f"{head}@{form}_lv{level}"
    return f"{parent_id}@base_lv{level}"


def expand_level_variants(rec: dict):
    """For CombatLimitBurst records with embedded per-level source data,
    emit one variant record per level and rewrite level_refs to the
    actual variant ids. Returns list including the (mutated) parent."""
    if rec.get("entity") != "CombatLimitBurst":
        return [rec]
    nf = rec.get("native_fields") or {}
    items = _lb_level_items(nf)
    if not items:
        return [rec]
    parent_id = rec["id"]
    variant_ids = [_level_variant_id(parent_id, n) for n, _ in items]
    combat = rec.get("combat") or {}
    combat["level_refs"] = variant_ids
    combat["level_count"] = len(items)
    out = [rec]
    for (n, data), vid in zip(items, variant_ids):
        v = dict(rec)
        v["id"] = vid
        vc = dict(combat)
        vc.pop("level_refs", None)
        vc["level"] = n
        vc["level_data"] = data  # raw source level payload preserved
        v["combat"] = vc
        v["decoder"] = {"status": "level_variant",
                        "mapper": MAPPER_VERSION}
        out.append(v)
    return out


def build(norm_dir: str, out_dir: str) -> dict:
    """Convert all normalized records; returns run stats."""
    canon_dir = os.path.join(out_dir, "canonical")
    os.makedirs(canon_dir, exist_ok=True)
    stats = {"input_records": 0, "combat_records": 0,
             "skipped_noncombat": 0, "per_entity": {},
             "collisions_resolved": 0, "errors": []}

    collisions, rowinfo = scan_collisions(norm_dir)
    stats["colliding_ids"] = len(collisions)
    kind_to_entity = {k: v for k, v in cs.ENTITY_MAP.items()}

    handles = {}
    seen_ids = set()
    row_counters = {}
    try:
        for ent, fn, line in _iter_normalized(norm_dir):
            stats["input_records"] += 1
            try:
                rec = convert_record(ent, line)
            except Exception as exc:  # never lose a record silently
                stats["errors"].append(
                    {"file": f"{ent}/{fn}", "error": repr(exc)})
                continue
            if rec is None:
                stats["skipped_noncombat"] += 1
                continue
            ce = rec["entity"]
            rid = rec["id"]
            prov = str(line.get("provider") or
                       (rec.get("provenance") or {}).get("provider", "?"))
            src = str(line.get("source_path") or
                      (rec.get("provenance") or {}).get("source", "?"))
            groups = collisions.get((ce, rid))
            if groups:
                new_id = _assigned_id(rid, groups, prov, src)
                if new_id != rid:
                    rec["id"] = new_id
                    stats["collisions_resolved"] += 1
            # Same-(provider,source) duplicate ids: the normalized layer
            # collapses multi-row source records (e.g. elvlin per-level
            # F_LIMITBURST_LV_MST rows) onto one canonical id. The row
            # with the LOWEST source line keeps the plain id; all other
            # rows get '__line<line>' (or a content-hash fallback when no
            # line exists) — fully independent of traversal order.
            # Semantics of the collapsed dimension are NOT invented.
            ri = rowinfo.get((ce, rid, prov, src))
            if ri is not None and ri["count"] > 1:
                ln = (rec.get("provenance") or {}).get("line")
                ln = ln if isinstance(ln, int) and not isinstance(
                    ln, bool) else None
                if ln is not None and ln == ri["min_line"]:
                    pass  # earliest source row keeps the plain id
                elif ln is not None:
                    rec["id"] = _suffixed(rec["id"], f"line{ln}")
                    stats["same_source_duplicates"] = \
                        stats.get("same_source_duplicates", 0) + 1
                else:
                    import hashlib
                    inner = line.get("record", line)
                    h = hashlib.sha1(json.dumps(
                        inner, sort_keys=True, ensure_ascii=False,
                        default=str).encode("utf-8")).hexdigest()[:8]
                    if ri["min_line"] is None and h == min(
                            ri["hashes"]):
                        pass  # deterministic keep for line-less groups
                    else:
                        rec["id"] = _suffixed(rec["id"], f"row{h}")
                        stats["same_source_duplicates"] = \
                            stats.get("same_source_duplicates", 0) + 1
            _remap_combat_refs(rec.get("combat") or {}, prov,
                               collisions, kind_to_entity)
            variants = expand_level_variants(rec)
            for vrec in variants:
                vce = vrec["entity"]
                if vce not in handles:
                    path = os.path.join(canon_dir, f"{vce}.jsonl")
                    handles[vce] = open(path, "w", encoding="utf-8")
                handles[vce].write(cs.dumps(vrec) + "\n")
                stats["combat_records"] += 1
                stats["per_entity"][vce] = \
                    stats["per_entity"].get(vce, 0) + 1
                if vrec is not rec:
                    stats["level_variants"] = \
                        stats.get("level_variants", 0) + 1
    finally:
        for h in handles.values():
            h.close()
    # manifest
    manifest = {
        "schema_version": cs.COMBAT_SCHEMA_VERSION,
        "mapper": MAPPER_VERSION,
        "stats": stats,
        "entities": sorted(handles.keys()),
    }
    with open(os.path.join(out_dir, "manifest.json"), "w",
              encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2, sort_keys=True)
        fh.write("\n")
    return stats
