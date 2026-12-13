"""Versioned effect decoder registry for FFBE combat data (V2.12A).

effects_raw entries observed in aEnigmatic normalized records have the
shape::

    [t1, t2, effect_id, params]

where ``params`` is a variable-length numeric array (1-10 elements
observed). The structural format itself is VERIFIED_SOURCE (it appears
consistently across ability, passive, limitburst and field_effect
records). Per-opcode semantics are NOT assumed: an opcode is only
assigned meaning when the registry carries an evidence-backed entry.

Unknown opcodes are NEVER treated as no-ops. They are preserved
verbatim with confidence UNKNOWN so future research can decode them.
"""

from __future__ import annotations

import json
import os

_REGISTRY_PATH = os.path.join(os.path.dirname(__file__),
                              "effect_registry.json")

_FORMAT_CONFIDENCE = "VERIFIED_SOURCE"
_FORMAT_NOTE = (
    "effects_raw entry shape [t1,t2,effect_id,params] verified across "
    "aenigmatic ability/passive/limitburst/field_effect records; "
    "per-parameter semantics unverified"
)

_cache = {"mtime": None, "data": None}


def load_registry(path: str = _REGISTRY_PATH) -> dict:
    """Load registry; reloads when the file changes (mtime-keyed)."""
    mtime = os.path.getmtime(path)
    if _cache["data"] is None or _cache["mtime"] != mtime:
        with open(path, "r", encoding="utf-8") as fh:
            _cache["data"] = json.load(fh)
        _cache["mtime"] = mtime
    return _cache["data"]


def _opcode_key(entry) -> str | None:
    if not (isinstance(entry, list) and len(entry) >= 4):
        return None
    t1, t2, eid = entry[0], entry[1], entry[2]
    if not all(isinstance(x, int) and not isinstance(x, bool)
               for x in (t1, t2, eid)):
        return None
    return f"{t1},{t2},{eid}"


def decode_effects_raw(raw, registry: dict | None = None,
                       texts: list | None = None) -> dict:
    """Decode a list of effects_raw entries.

    Returns::

        {"format": {...}, "effects": [decoded...],
         "unknown_opcodes": [keys...], "confidence": "..."}

    Each decoded effect keeps the raw entry under ``raw`` so nothing is
    lost even when semantics are unknown.
    """
    reg = registry if registry is not None else load_registry()
    opcodes = reg.get("opcodes", {})
    texts = texts or []
    out_effects = []
    unknown = []
    worst = _FORMAT_CONFIDENCE
    rank = {c: i for i, c in enumerate(
        ("VERIFIED_SOURCE", "VERIFIED_CROSS_SOURCE",
         "COMMUNITY_DERIVED", "PROVISIONAL", "UNKNOWN"))}

    for entry in raw or []:
        key = _opcode_key(entry)
        if key is None:
            out_effects.append({
                "status": "malformed",
                "confidence": "UNKNOWN",
                "raw": entry,
            })
            worst = "UNKNOWN" if rank["UNKNOWN"] > rank.get(worst, 0) \
                else worst
            continue
        spec = opcodes.get(key)
        t1, t2, eid = entry[0], entry[1], entry[2]
        params = entry[3] if isinstance(entry[3], list) else entry[3:]
        dec = {
            "opcode": [t1, t2, eid],
            "opcode_key": key,
            "params": params,
            "raw": entry,
        }
        extra = entry[4:] if len(entry) > 4 else []
        if extra:
            dec["extra"] = extra
        if spec:
            dec["status"] = spec.get("status", "decoded")
            dec["confidence"] = spec.get("confidence", "PROVISIONAL")
            if spec.get("semantics"):
                dec["semantics"] = spec["semantics"]
            if spec.get("param_names"):
                dec["param_names"] = spec["param_names"]
            if spec.get("evidence"):
                dec["evidence"] = spec["evidence"]
        else:
            dec["status"] = "unknown_opcode"
            dec["confidence"] = "UNKNOWN"
            unknown.append(key)
        # Attach text evidence positionally when counts align; otherwise
        # keep texts at the group level only (never guess alignment).
        out_effects.append(dec)
        c = dec["confidence"]
        if rank.get(c, 4) > rank.get(worst, 0):
            worst = c

    result = {
        "format": {"confidence": _FORMAT_CONFIDENCE, "note": _FORMAT_NOTE},
        "effects": out_effects,
        "effect_count": len(out_effects),
        "unknown_opcodes": sorted(set(unknown)),
        "confidence": worst,
    }
    # Preserve human-readable effect text verbatim (aEnigmatic ships
    # descriptive strings alongside effects_raw).
    flat_texts = []
    for t in texts or []:
        if isinstance(t, str):
            flat_texts.append(t)
        elif isinstance(t, list):
            flat_texts.extend(x for x in t if isinstance(x, str))
    if flat_texts:
        result["text_evidence"] = flat_texts
    return result


def registry_stats(registry: dict | None = None) -> dict:
    reg = registry if registry is not None else load_registry()
    opcodes = reg.get("opcodes", {})
    by_conf = {}
    for spec in opcodes.values():
        c = spec.get("confidence", "UNKNOWN")
        by_conf[c] = by_conf.get(c, 0) + 1
    return {
        "registry_version": reg.get("registry_version"),
        "opcode_entries": len(opcodes),
        "by_confidence": by_conf,
    }
