"""V2.12A canonical combat schema — versioned, typed, deterministic.

Combat entities wrap normalized records (tools/normalization) into a
typed combat-facing shape. Every record preserves:

- canonical identity ``kind:REGION:native_id@form`` (GL/JP safe)
- full ``native_fields`` payload (unknown raw fields are never dropped)
- ``SourceProvenance`` (provider, pinned revision, source path, class)
- ``decoder`` block describing decode status/confidence

Sub-objects (CombatStats, CombatDamageDescriptor, CombatHitSequence,
CombatTargetRule) are embedded typed dicts — they are not separate
identity records. Missing values stay absent; ``null`` is only emitted
when the source explicitly carries null.

COMBAT_SCHEMA_VERSION is bumped on any incompatible shape change;
``combat_schema_version`` is stamped on every emitted record.
"""

from __future__ import annotations

import json

COMBAT_SCHEMA_VERSION = "1.0.0"

# Normalized entity directory -> canonical combat entity.
# Entities not listed are non-combat and are not converted.
ENTITY_MAP = {
    "unit": "CombatUnit",
    "unitform": "CombatUnitForm",
    "unitstats": "CombatStats",
    "ability": "CombatAbility",
    "passive": "CombatPassive",
    "limitburst": "CombatLimitBurst",
    "superlimitburst": "CombatLimitBurst",
    "effect": "CombatEffect",
    "effectgroup": "CombatEffect",
    "chainfamily": "CombatChainFamily",
    "enemy": "CombatEnemy",
    "enemyskill": "CombatAbility",
    "aiaction": "CombatAIAction",
    "braveshift": "CombatModifier",
    "leaderskill": "CombatModifier",
    "latentability": "CombatModifier",
    "abilityenhancement": "CombatModifier",
    "weapon": "CombatModifier",
    "armor": "CombatModifier",
    "accessory": "CombatModifier",
    "equipment": "CombatModifier",
    "materia": "CombatModifier",
    "visioncard": "CombatModifier",
    "esper": "CombatModifier",
    "esperboard": "CombatModifier",
}

COMBAT_ENTITIES = tuple(sorted(set(ENTITY_MAP.values())))

# Confidence classes (V2.12A spec §4).
CONFIDENCE = (
    "VERIFIED_SOURCE",        # evidenced directly in shipped source data
    "VERIFIED_CROSS_SOURCE",  # corroborated across >=2 independent sources
    "COMMUNITY_DERIVED",      # community/wiki knowledge, not source-verified
    "PROVISIONAL",            # structural inference pending verification
    "UNKNOWN",                # no evidence; preserved opaquely
)

# Field specs: entity -> {field: {"req": bool, "type": str}}
# Types mirror tools/data_architecture/schemas.py plus "subobj".
SCHEMA = {
    "CombatUnit": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatUnitForm": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatStats": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatAbility": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatEffect": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatTargetRule": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatDamageDescriptor": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatHitSequence": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatChainFamily": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatLimitBurst": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatPassive": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatEnemy": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatAIAction": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
    },
    "CombatModifier": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "CombatFieldEffect": {
        "id": {"req": True, "type": "id"},
        "entity": {"req": True, "type": "str"},
        "region": {"req": True, "type": "str"},
        "provenance": {"req": True, "type": "obj"},
        "native_fields": {"req": True, "type": "obj"},
        "combat": {"req": True, "type": "obj"},
        "decoder": {"req": True, "type": "obj"},
    },
    "SourceProvenance": {
        "provider": {"req": True, "type": "str"},
        "revision": {"req": True, "type": "str"},
        "source": {"req": True, "type": "str"},
        "record_class": {"req": True, "type": "str"},
        "original": {"req": True, "type": "bool"},
    },
}

_TYPE_CHECKS = {
    "str": lambda v: isinstance(v, str),
    "int": lambda v: isinstance(v, int) and not isinstance(v, bool),
    "num": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "bool": lambda v: isinstance(v, bool),
    "id": lambda v: isinstance(v, str) and ":" in v,
    "idlist": lambda v: isinstance(v, list),
    "strlist": lambda v: isinstance(v, list)
    and all(isinstance(x, str) for x in v),
    "obj": lambda v: isinstance(v, dict),
    "any": lambda v: True,
}


def schema_version() -> str:
    return COMBAT_SCHEMA_VERSION


def validate_record(entity: str, record: dict) -> list[str]:
    """Return list of schema violations; empty means valid."""
    errors = []
    spec = SCHEMA.get(entity)
    if spec is None:
        return [f"unknown combat entity {entity!r}"]
    if not isinstance(record, dict):
        return ["record is not an object"]
    if record.get("schema_version") != COMBAT_SCHEMA_VERSION:
        errors.append(
            f"{entity}: schema_version {record.get('schema_version')!r} "
            f"!= {COMBAT_SCHEMA_VERSION!r}")
    for name, fspec in spec.items():
        if name not in record:
            if fspec.get("req"):
                errors.append(f"{entity}.{name}: required field missing")
            continue
        val = record[name]
        if val is None and not fspec.get("req"):
            continue
        check = _TYPE_CHECKS.get(fspec.get("type", "any"))
        if check is None:
            errors.append(f"{entity}.{name}: unknown type "
                          f"{fspec.get('type')!r}")
            continue
        if not check(val):
            errors.append(
                f"{entity}.{name}: expected {fspec.get('type')}, "
                f"got {type(val).__name__}")
    return errors


def dumps(record: dict) -> str:
    """Deterministic serialization: sorted keys, compact, UTF-8."""
    return json.dumps(record, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False)
