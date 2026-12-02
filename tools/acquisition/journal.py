"""Idempotent acquisition journal.

Tracks which provider/revision/entry has been downloaded, verified, and
extracted. The journal makes every acquisition step idempotent: re-running a
completed step is a no-op and never re-downloads or re-extracts already
finished work.
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, List, Optional, Tuple

PENDING = "pending"
DOWNLOADED = "downloaded"
VERIFIED = "verified"
EXTRACTED = "extracted"
FAILED = "failed"


class JournalError(Exception):
    """Raised when the journal cannot be read or written."""


def load_journal(path: str) -> Tuple[Dict[str, Any], Optional[str]]:
    """Load the journal.

    Returns ``(data, None)`` or ``(None, error_message)``. A missing file is
    treated as an empty journal.
    """
    if not os.path.exists(path):
        return {"entries": []}, None
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
        if not isinstance(data, dict) or "entries" not in data:
            return None, "journal: missing 'entries' list"
        return data, None
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return None, f"{type(exc).__name__}: {exc}"


def save_journal(path: str, data: Dict[str, Any]) -> Optional[str]:
    """Atomically write the journal to ``path``."""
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


def _entry_index(entries: List[Dict[str, Any]], key: Dict[str, str]) -> Optional[int]:
    for index, entry in enumerate(entries):
        if all(entry.get(k) == v for k, v in key.items()):
            return index
    return None


def get_status(
    journal: Dict[str, Any],
    provider: str,
    revision: str,
    entry_id: str,
    step: str,
) -> str:
    """Return the status of a (provider, revision, entry, step) tuple."""
    key = {"provider": provider, "revision": revision, "entry_id": entry_id, "step": step}
    index = _entry_index(journal.get("entries", []), key)
    if index is None:
        return PENDING
    return str(journal["entries"][index].get("status", PENDING))


def set_status(
    journal: Dict[str, Any],
    provider: str,
    revision: str,
    entry_id: str,
    step: str,
    status: str,
    sha256: Optional[str] = None,
    size_bytes: Optional[int] = None,
    error: Optional[str] = None,
) -> None:
    """Record (or update) the status of a journal entry."""
    key = {"provider": provider, "revision": revision, "entry_id": entry_id, "step": step}
    entries = journal.setdefault("entries", [])
    index = _entry_index(entries, key)
    record: Dict[str, Any] = {
        "provider": provider,
        "revision": revision,
        "entry_id": entry_id,
        "step": step,
        "status": status,
    }
    if sha256 is not None:
        record["sha256"] = sha256
    if size_bytes is not None:
        record["size_bytes"] = int(size_bytes)
    if error is not None:
        record["error"] = error
    if index is None:
        entries.append(record)
    else:
        entries[index] = record


def is_done(journal: Dict[str, Any], provider: str, revision: str, entry_id: str, step: str) -> bool:
    """Return True if the given step for the entry is already finished."""
    return get_status(journal, provider, revision, entry_id, step) in (DOWNLOADED, VERIFIED, EXTRACTED)


def summary(journal: Dict[str, Any]) -> Dict[str, int]:
    """Return a count of entries by status."""
    counts: Dict[str, int] = {}
    for entry in journal.get("entries", []):
        status = str(entry.get("status", PENDING))
        counts[status] = counts.get(status, 0) + 1
    return counts
