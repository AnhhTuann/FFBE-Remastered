"""Dry-run acquisition planning.

Computes the full download/extraction plan from a manifest without touching
the network or disk (beyond reading free space). Reports total size, per-entry
size, and whether the plan fits on disk.
"""

from __future__ import annotations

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


def build_plan(
    manifest_path: str,
    dest_dir: str,
    provider: str,
    revision: str,
) -> Tuple[Dict[str, Any], Optional[str]]:
    """Build a dry-run acquisition plan.

    Returns ``(plan, None)`` or ``(None, error_message)``. The plan contains
    per-entry destination paths, sizes, and a disk-fit verdict.
    """
    import json

    data, error = None, None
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
    free = free_disk_bytes(dest_dir)

    plan_entries: List[Dict[str, Any]] = []
    for entry in entries:
        archive_path = os.path.join(dest_dir, "archives", provider, revision, f"{entry['id']}.zip")
        plan_entries.append(
            {
                "id": entry["id"],
                "url": entry["url"],
                "size_bytes": entry["size"],
                "sha256": entry["sha256"],
                "unpacked_size_bytes": entry.get("unpacked_size"),
                "archive_path": archive_path,
                "extract_dir": os.path.join(dest_dir, "extracted", provider, revision, entry["id"]),
            }
        )

    fits = free >= total_download
    plan: Dict[str, Any] = {
        "provider": provider,
        "revision": revision,
        "manifest_path": manifest_path,
        "dest_dir": dest_dir,
        "entry_count": len(entries),
        "total_download_size_bytes": total_download,
        "total_unpacked_size_bytes": total_unpacked,
        "free_disk_bytes": free,
        "fits_on_disk": fits,
        "parse_errors": parse_errors,
        "entries": plan_entries,
    }
    return plan, None
