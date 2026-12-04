"""Content pack manifest validation — fail closed on rights."""

from __future__ import annotations

import json
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PACK_DIR = os.path.join(ROOT, "data", "canonical", "packs")
AUTHZ_PATH = os.path.join(ROOT, "data", "canonical",
                          "authorizations.json")


def load_authorizations():
    """Independent rights authorization registry.

    Grants must reference an entry here — self-declared pack fields are
    not sufficient evidence for runtime_usage.
    """
    try:
        with open(AUTHZ_PATH, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, json.JSONDecodeError):
        return {"authorizations": []}

PERMISSIONS = {"local_research", "runtime_usage",
               "remote_backup", "redistribution"}
PACK_ID_RE = re.compile(r"^[a-z][a-z0-9_\-]*$")


def validate_pack(pack: dict) -> list[str]:
    errors = []
    for field in ("pack_id", "schema_version", "region", "contents",
                  "checksums", "provenance", "rights"):
        if field not in pack:
            errors.append(f"missing '{field}'")
    pid = pack.get("pack_id", "")
    if pid and not PACK_ID_RE.match(pid):
        errors.append(f"bad pack_id {pid!r}")
    if pack.get("region") not in {"GL", "JP", "SHARED", "CUSTOM"}:
        errors.append(f"bad region {pack.get('region')!r}")
    # CUSTOM packs must not shadow original IDs: contents entries
    # must use custom_* namespaced record refs.
    for i, c in enumerate(pack.get("contents", [])):
        ref = c.get("ref", "") if isinstance(c, dict) else ""
        if pack.get("region") == "CUSTOM":
            try:
                import identity as _ident
                ok = str(ref).startswith("custom_") or (
                    _ident.parse(str(ref)) is not None
                    and _ident.parse(str(ref)).region == "CUSTOM")
            except ImportError:
                ok = str(ref).startswith("custom_")
            if ref and not ok:
                errors.append(
                    f"contents[{i}]: CUSTOM pack ref must be "
                    "custom_* or *:CUSTOM:*")
    rights = pack.get("rights") or {}
    granted = rights.get("granted") or []
    for g in granted:
        if g not in PERMISSIONS:
            errors.append(f"rights.granted: unknown permission {g!r}")
    # Fail closed: runtime_usage requires local_research AND
    # independent authorization evidence (not self-declared).
    if "runtime_usage" in granted:
        if "local_research" not in granted:
            errors.append("runtime_usage granted without local_research")
        ev = rights.get("evidence") or {}
        if not ev.get("authorized_by") or not ev.get("reference"):
            errors.append(
                "runtime_usage requires rights.evidence "
                "{authorized_by, reference}")
        else:
            # evidence must resolve to an entry in the independent
            # authorization registry, not just a self-declared string
            ref = str(ev.get("reference"))
            authz = load_authorizations().get("authorizations") or []
            match = [a for a in authz
                     if isinstance(a, dict)
                     and (a.get("id") == ref
                          or a.get("reference") == ref)]
            if not match:
                errors.append(
                    f"rights.evidence.reference {ref!r} not found in "
                    "data/canonical/authorizations.json")
            elif "runtime_usage" not in (match[0].get("grants") or []):
                errors.append(
                    f"authorization {ref!r} does not grant "
                    "runtime_usage")
    prov = pack.get("provenance") or {}
    if not prov.get("source"):
        errors.append("provenance.source required")
    if not pack.get("checksums"):
        errors.append("checksums required (may be empty-map w/ note)")
    return errors


def pack_paths():
    if not os.path.isdir(PACK_DIR):
        return []
    return sorted(os.path.join(PACK_DIR, f)
                  for f in os.listdir(PACK_DIR) if f.endswith(".json"))
