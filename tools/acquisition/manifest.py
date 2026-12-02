"""Manifest parsing and validation for source acquisition.

Parses provider manifests (e.g. Elvlin ``data/latest.json``) into a canonical
list of download entries. Every entry is validated for required fields and
checksum format before being admitted to the acquisition pipeline.
"""

from __future__ import annotations

import json
import os
import re
from typing import Any, Dict, List, Optional, Tuple

SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")

REQUIRED_FIELDS = ("id", "url", "size", "sha256")


class ManifestError(Exception):
    """Raised when a manifest is malformed or fails validation."""


def load_manifest(path: str) -> Tuple[Dict[str, Any], Optional[str]]:
    """Load a JSON manifest.

    Returns ``(data, None)`` on success or ``(None, error_message)`` on
    failure. Never raises for missing/unreadable/invalid JSON.
    """
    if not path:
        return None, "no path supplied"
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            return json.load(handle), None
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return None, f"{type(exc).__name__}: {exc}"


def validate_entry(entry: Any, index: int) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
    """Validate a single manifest entry.

    Returns ``(normalized_entry, None)`` or ``(None, error_message)``.
    """
    if not isinstance(entry, dict):
        return None, f"entry[{index}]: not an object"
    missing = [field for field in REQUIRED_FIELDS if field not in entry]
    if missing:
        return None, f"entry[{index}]: missing fields {missing}"
    entry_id = entry["id"]
    if not isinstance(entry_id, str) or not entry_id:
        return None, f"entry[{index}]: 'id' must be a non-empty string"
    url = entry["url"]
    if not isinstance(url, str) or not url:
        return None, f"entry[{index}]: 'url' must be a non-empty string"
    size = entry["size"]
    if not isinstance(size, int) or size < 0:
        return None, f"entry[{index}]: 'size' must be a non-negative integer"
    sha256 = entry["sha256"]
    if not isinstance(sha256, str) or not SHA256_RE.match(sha256):
        return None, f"entry[{index}]: 'sha256' must be a 64-char hex digest"
    return {
        "id": entry_id,
        "url": url,
        "size": int(size),
        "sha256": sha256.lower(),
        "unpacked_size": entry.get("unpackedSize"),
    }, None


def parse_manifest(data: Any) -> Tuple[List[Dict[str, Any]], List[str]]:
    """Parse a manifest object into validated entries.

    Returns ``(entries, errors)``. Entries that fail validation are skipped
    and their errors appended to ``errors``.
    """
    entries: List[Dict[str, Any]] = []
    errors: List[str] = []
    if not isinstance(data, dict):
        errors.append("manifest: top level is not an object")
        return entries, errors
    raw_packs = data.get("packs", [])
    if not isinstance(raw_packs, list):
        errors.append("manifest: 'packs' is not a list")
        return entries, errors
    seen_ids: set[str] = set()
    for index, raw in enumerate(raw_packs):
        entry, error = validate_entry(raw, index)
        if error is not None:
            errors.append(error)
            continue
        if entry["id"] in seen_ids:
            errors.append(f"entry[{index}]: duplicate id '{entry['id']}'")
            continue
        seen_ids.add(entry["id"])
        entries.append(entry)
    return entries, errors


def total_download_size(entries: List[Dict[str, Any]]) -> int:
    """Return the summed download size (bytes) of all entries."""
    return sum(int(entry["size"]) for entry in entries)


def total_unpacked_size(entries: List[Dict[str, Any]]) -> int:
    """Return the summed unpacked size (bytes) of all entries, when known."""
    total = 0
    for entry in entries:
        unpacked = entry.get("unpacked_size")
        if isinstance(unpacked, int) and unpacked >= 0:
            total += unpacked
    return total


def find_entry(entries: List[Dict[str, Any]], entry_id: str) -> Optional[Dict[str, Any]]:
    """Return the entry with the given id, or ``None`` if absent."""
    for entry in entries:
        if entry["id"] == entry_id:
            return entry
    return None
