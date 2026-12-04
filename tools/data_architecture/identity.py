"""Canonical identity: kind:REGION:native_id@form

Extends V1 game/core/content_id.gd semantics to Python tooling.
Regions: GL, JP, SHARED, CUSTOM, UNKNOWN.
"""

from __future__ import annotations

import os
import re

REGIONS = {"GL", "JP", "SHARED", "CUSTOM", "UNKNOWN"}
_SCHEMA_ENTITIES = os.path.join(
    os.path.dirname(__file__), "..", "..", "data", "canonical",
    "schemas", "entities.json")


def _load_kinds():
    try:
        import json
        with open(_SCHEMA_ENTITIES, "r", encoding="utf-8") as fh:
            return set(json.load(fh).get("entities", {}).keys())
    except OSError:
        return set()


KINDS = _load_kinds() or {
    "unit", "unitform", "ability", "magic", "passive", "limitburst",
    "superlimitburst", "effect", "effectgroup", "chainfamily",
    "hittiming", "targetingrule", "battleruleprofile", "enemy",
    "enemypart", "enemyskill", "aicondition", "aiaction",
    "encounter", "battlewave", "weapon", "armor", "accessory",
    "materia", "item", "equipmentrestriction", "recipe",
    "visioncard", "esper", "esperboard", "abilityenhancement",
    "latentability", "storyseason", "storychapter", "scenario",
    "dialogue", "world", "town", "area", "maproute", "dungeon",
    "mission", "questobjective", "reward", "droptable", "currency",
    "currencymount", "shop", "exchangeoffer", "customerlimit",
    "rewardpolicy", "banner", "summonpool", "ratetable",
    "summonoffer", "stepuprule", "guaranteerule", "pitypolicy",
    "unitselector", "bannerfamily", "eventdefinition",
    "eventoccurrence", "historicalschedule", "availabilitypolicy",
    "eventstage", "eventmission", "eventreward", "eventcurrency",
    "eventexchange", "raiddefinition", "raidsummonpool",
    "collaborationseries", "collaborationpack", "trialdefinition",
    "arenadefinition", "darkvisionsdefinition", "clashofwillsdefinition",
    "scoringrule", "moderewardpolicy", "assetreference",
    "spritesheet", "spriteframe", "animationsequence", "illustration",
    "icon", "battlebackground", "audioreference",
    "containermemberreference", "custom",
}

_FORM_RE = re.compile(r"^[a-z0-9_\-]+$")
_NATIVE_RE = re.compile(r"^[A-Za-z0-9_\-\.]+$")


class Identity:
    __slots__ = ("kind", "region", "native_id", "form")

    def __init__(self, kind, region, native_id, form="base"):
        self.kind = kind.strip().lower()
        self.region = region.strip().upper()
        self.native_id = native_id.strip()
        self.form = (form or "base").strip().lower() or "base"

    def as_text(self):
        return f"{self.kind}:{self.region}:{self.native_id}@{self.form}"

    def base_text(self):
        return f"{self.kind}:{self.region}:{self.native_id}"

    def is_valid(self):
        return (
            self.kind in KINDS
            and self.region in REGIONS
            and bool(_NATIVE_RE.match(self.native_id))
            and bool(_FORM_RE.match(self.form))
        )

    def __eq__(self, other):
        return isinstance(other, Identity) and self.as_text() == other.as_text()

    def __hash__(self):
        return hash(self.as_text())

    def __repr__(self):
        return f"Identity({self.as_text()!r})"


def parse(value: str):
    """Parse 'kind:REGION:native_id@form'; returns Identity or None."""
    if not isinstance(value, str):
        return None
    parts = value.strip().split(":", 2)
    if len(parts) != 3:
        return None
    kind, region, rest = parts
    if "@" in rest:
        native, _, form = rest.partition("@")
    else:
        native, form = rest, "base"
    ident = Identity(kind, region, native, form)
    return ident if ident.is_valid() else None


def serialize(kind, region, native_id, form="base") -> str:
    return Identity(kind, region, native_id, form).as_text()


def validate_identities(records) -> list[str]:
    """records: iterable of dicts possibly containing 'id' or 'content_id'."""
    errors = []
    for i, rec in enumerate(records):
        if not isinstance(rec, dict):
            errors.append(f"record[{i}]: not an object")
            continue
        raw = rec.get("id", rec.get("content_id"))
        if raw is None:
            errors.append(f"record[{i}]: missing id")
            continue
        if parse(str(raw)) is None:
            errors.append(f"record[{i}]: invalid identity {raw!r}")
    return errors


def collision_key(ident: Identity):
    """GL/JP same native_id => potential collision pair (never auto-merge)."""
    return (ident.kind, ident.native_id)
