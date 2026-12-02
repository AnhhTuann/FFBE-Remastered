"""Source registry for tracking acquired providers and revisions.

The registry is a JSON file that records each provider/revision that has been
verified as available, along with its manifest path, entry count, total size,
license, and redistribution restrictions. It never contains original game data.
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, Optional, Tuple

from .manifest import load_manifest, parse_manifest, total_download_size


class RegistryError(Exception):
    """Raised when the registry cannot be read or written."""


def load_registry(path: str) -> Tuple[Dict[str, Any], Optional[str]]:
    """Load the source registry.

    Returns ``(data, None)`` or ``(None, error_message)``. A missing file is
    treated as an empty registry rather than an error.
    """
    if not os.path.exists(path):
        return {"providers": {}}, None
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
        if not isinstance(data, dict) or "providers" not in data:
            return None, "registry: missing 'providers' object"
        return data, None
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return None, f"{type(exc).__name__}: {exc}"


def save_registry(path: str, data: Dict[str, Any]) -> Optional[str]:
    """Atomically write the registry to ``path``."""
    try:
        os.makedirs(os.path.dirname(os.path.abspath(path)) or ".", exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="\n") as handle:
            json.dump(data, handle, indent=2, sort_keys=True, ensure_ascii=False)
            handle.write("\n")
        os.replace(tmp, path)
        return None
    except OSError as exc:
        return f"{type(exc).__name__}: {exc}"


def register_provider(
    registry: Dict[str, Any],
    provider: str,
    revision: str,
    manifest_path: str,
    region: str,
    license_id: str,
    redistribution: str,
) -> Tuple[Dict[str, Any], Optional[str]]:
    """Register (or update) a provider/revision in the registry.

    Parses the manifest to record entry count and total size. Returns the
    updated registry and an error message (None on success).
    """
    data, error = load_manifest(manifest_path)
    if error is not None:
        return registry, f"provider '{provider}': cannot load manifest: {error}"
    entries, parse_errors = parse_manifest(data)
    if parse_errors:
        return registry, f"provider '{provider}': manifest parse errors: {'; '.join(parse_errors)}"

    providers = registry.setdefault("providers", {})
    provider_entry = providers.setdefault(provider, {})
    provider_entry["license"] = license_id
    provider_entry["redistribution_restrictions"] = redistribution
    revisions = provider_entry.setdefault("revisions", {})
    revisions[revision] = {
        "manifest_path": manifest_path,
        "region": region,
        "entry_count": len(entries),
        "total_download_size_bytes": total_download_size(entries),
        "status": "verified_available",
        "parse_errors": parse_errors,
    }
    return registry, None
