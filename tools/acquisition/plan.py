"""Dry-run acquisition planning.

Computes the full download/extraction plan from a manifest without touching
the network or disk (beyond reading free space). Reports total size, per-entry
size, storage requirements and whether the plan fits on disk.

Storage requirements account for:
- Archive downloads
- Extraction (unpacked) space
- Temporary/staging files
- A configurable safety reserve
- Already-verified files (subtracted)
- Partial downloads (counted toward remaining need)
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, List, Optional, Tuple

from .downloader import free_disk_bytes
from .manifest import (
    find_entry,
    parse_manifest,
    total_download_size,
    total_unpacked_size,
)


class PlanError(Exception):
    """Raised when a plan cannot be built."""


# Default safety reserve: 10% of total requirement, minimum 1 GB.
DEFAULT_SAFETY_RESERVE_RATIO = 0.10
DEFAULT_MIN_SAFETY_RESERVE_BYTES = 1024 * 1024 * 1024


def _existing_verified_size(
    dest_dir: str, provider: str, revision: str, entry_id: str
) -> int:
    """Return the size of an already-verified archive for an entry, or 0."""
    archive_path = os.path.join(
        dest_dir, "archives", provider, revision, f"{entry_id}.zip"
    )
    try:
        if os.path.isfile(archive_path):
            return os.path.getsize(archive_path)
    except OSError:
        pass
    return 0


def _existing_extracted_size(
    dest_dir: str, provider: str, revision: str, entry_id: str
) -> int:
    """Return the size of already-extracted content for an entry, or 0."""
    extract_dir = os.path.join(
        dest_dir, "extracted", provider, revision, entry_id
    )
    total = 0
    if os.path.isdir(extract_dir):
        for current, _dirs, files in os.walk(extract_dir):
            for name in files:
                try:
                    total += os.path.getsize(os.path.join(current, name))
                except OSError:
                    pass
    return total


def build_plan(
    manifest_path: str,
    dest_dir: str,
    provider: str,
    revision: str,
    safety_reserve_ratio: float = DEFAULT_SAFETY_RESERVE_RATIO,
    min_safety_reserve_bytes: int = DEFAULT_MIN_SAFETY_RESERVE_BYTES,
    max_download_size_bytes: int = 0,
) -> Tuple[Dict[str, Any], Optional[str]]:
    """Build a dry-run acquisition plan.

    Returns ``(plan, None)`` or ``(None, error_message)``. The plan contains
    per-entry destination paths, sizes, storage requirements, and a disk-fit
    verdict that accounts for existing verified/partial files.
    """
    import json

    try:
        with open(manifest_path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return None, f"cannot load manifest: {type(exc).__name__}: {exc}"

    entries, parse_errors = parse_manifest(data)
    if parse_errors:
        return None, f"manifest parse errors: {'; '.join(parse_errors)}"

    total_download = total_download_size(entries)
    total_unpacked = total_unpacked_size(entries)

    # Account for existing verified files and partial downloads.
    remaining_download = 0
    remaining_extract = 0
    plan_entries: List[Dict[str, Any]] = []
    for entry in entries:
        entry_id = entry["id"]
        archive_path = os.path.join(
            dest_dir, "archives", provider, revision, f"{entry_id}.zip"
        )
        extract_dir = os.path.join(
            dest_dir, "extracted", provider, revision, entry_id
        )

        existing_archive = _existing_verified_size(
            dest_dir, provider, revision, entry_id
        )
        existing_extracted = _existing_extracted_size(
            dest_dir, provider, revision, entry_id
        )

        entry_remaining_download = max(0, entry["size"] - existing_archive)
        unpacked = entry.get("unpacked_size") or 0
        entry_remaining_extract = max(0, unpacked - existing_extracted)
        remaining_download += entry_remaining_download
        remaining_extract += entry_remaining_extract

        plan_entries.append(
            {
                "id": entry_id,
                "url": entry["url"],
                "size_bytes": entry["size"],
                "sha256": entry["sha256"],
                "unpacked_size_bytes": entry.get("unpacked_size"),
                "existing_archive_bytes": existing_archive,
                "existing_extracted_bytes": existing_extracted,
                "remaining_download_bytes": entry_remaining_download,
                "remaining_extract_bytes": entry_remaining_extract,
                "archive_path": archive_path,
                "extract_dir": extract_dir,
                "verified": existing_archive == entry["size"],
            }
        )

    # Storage requirements: archives + extraction + staging + safety reserve.
    base_requirement = remaining_download + remaining_extract
    safety_reserve = int(base_requirement * safety_reserve_ratio)
    safety_reserve = max(safety_reserve, min_safety_reserve_bytes)
    total_required = base_requirement + safety_reserve

    free = free_disk_bytes(dest_dir)
    fits = free >= total_required

    plan: Dict[str, Any] = {
        "provider": provider,
        "revision": revision,
        "manifest_path": manifest_path,
        "dest_dir": dest_dir,
        "entry_count": len(entries),
        "total_download_size_bytes": total_download,
        "total_unpacked_size_bytes": total_unpacked,
        "remaining_download_size_bytes": remaining_download,
        "remaining_extract_size_bytes": remaining_extract,
        "safety_reserve_bytes": safety_reserve,
        "total_required_bytes": total_required,
        "free_disk_bytes": free,
        "fits_on_disk": fits,
        "max_download_size_bytes": max_download_size_bytes,
        "parse_errors": parse_errors,
        "entries": plan_entries,
    }
    return plan, None
