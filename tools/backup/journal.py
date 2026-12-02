"""Persistent backup journal.

Tracks every backup operation: snapshot creation, upload, verification, and
restore. The journal makes backup operations idempotent and resumable.
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, List, Optional, Tuple

PENDING = "pending"
UPLOADED = "uploaded"
VERIFIED = "verified"
RESTORED = "restored"
FAILED = "failed"
SKIPPED = "skipped"


class JournalError(Exception):
    """Raised when the backup journal cannot be read or written."""


def load_journal(path: str) -> Tuple[Dict[str, Any], Optional[str]]:
    """Load the backup journal.

    Returns ``(data, None)`` or ``(None, error_message)``. A missing file is
    treated as an empty journal.
    """
    if not os.path.exists(path):
        return {"snapshots": [], "operations": []}, None
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
        if not isinstance(data, dict) or "snapshots" not in data:
            return None, "journal: missing 'snapshots' list"
        if "operations" not in data:
            data["operations"] = []
        return data, None
    except (OSError, json.JSONDecodeError) as exc:
        return None, f"{type(exc).__name__}: {exc}"


def save_journal(path: str, data: Dict[str, Any]) -> Optional[str]:
    """Atomically write the backup journal to ``path``."""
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


def record_operation(
    journal: Dict[str, Any],
    operation_id: str,
    snapshot_id: str,
    operation: str,
    status: str,
    detail: Optional[str] = None,
) -> None:
    """Record (or update) a backup operation."""
    operations = journal.setdefault("operations", [])
    record: Dict[str, Any] = {
        "operation_id": operation_id,
        "snapshot_id": snapshot_id,
        "operation": operation,
        "status": status,
    }
    if detail is not None:
        record["detail"] = detail

    # Update existing or append
    for index, existing in enumerate(operations):
        if existing.get("operation_id") == operation_id:
            operations[index] = record
            return
    operations.append(record)


def get_latest_snapshot(journal: Dict[str, Any]) -> Optional[str]:
    """Return the snapshot_id of the most recent completed snapshot, or None."""
    snapshots = journal.get("snapshots", [])
    if not snapshots:
        return None
    return snapshots[-1].get("snapshot_id")


def record_snapshot(journal: Dict[str, Any], snapshot_id: str, status: str) -> None:
    """Record a snapshot in the journal.

    Updates the status if the snapshot_id already exists, otherwise appends.
    """
    snapshots = journal.setdefault("snapshots", [])
    for entry in snapshots:
        if entry.get("snapshot_id") == snapshot_id:
            entry["status"] = status
            return
    snapshots.append({"snapshot_id": snapshot_id, "status": status})


def summary(journal: Dict[str, Any]) -> Dict[str, int]:
    """Return a count of operations by status."""
    counts: Dict[str, int] = {}
    for op in journal.get("operations", []):
        status = str(op.get("status", PENDING))
        counts[status] = counts.get(status, 0) + 1
    return counts
