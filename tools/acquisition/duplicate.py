"""Duplicate detection by SHA-256.

Prevents re-downloading or re-storing archives whose checksum has already been
seen, across providers and revisions.
"""

from __future__ import annotations

import os
from typing import Dict, Optional, Set


class DuplicateIndex:
    """Maps SHA-256 digests to the first (provider, revision, entry_id) seen."""

    def __init__(self) -> None:
        self._by_sha: Dict[str, str] = {}
        self._by_key: Dict[str, str] = {}

    def add(self, provider: str, revision: str, entry_id: str, sha256: str) -> Optional[str]:
        """Register a digest.

        Returns the existing key if this digest was already seen under a
        different (provider, revision, entry_id), otherwise None.
        """
        key = f"{provider}:{revision}:{entry_id}"
        existing = self._by_sha.get(sha256)
        if existing is not None and existing != key:
            return existing
        self._by_sha[sha256] = key
        self._by_key[key] = sha256
        return None

    def lookup(self, sha256: str) -> Optional[str]:
        """Return the (provider, revision, entry_id) that first owned this digest."""
        return self._by_sha.get(sha256)

    def digest_for(self, provider: str, revision: str, entry_id: str) -> Optional[str]:
        """Return the digest registered for a key, if any."""
        return self._by_key.get(f"{provider}:{revision}:{entry_id}")

    def all_digests(self) -> Set[str]:
        return set(self._by_sha.keys())


def load_index_from_journal(journal_entries) -> DuplicateIndex:
    """Build a DuplicateIndex from journal records that carry a sha256."""
    index = DuplicateIndex()
    for entry in journal_entries:
        provider = entry.get("provider")
        revision = entry.get("revision")
        entry_id = entry.get("entry_id")
        sha256 = entry.get("sha256")
        if provider and revision and entry_id and sha256:
            index.add(str(provider), str(revision), str(entry_id), str(sha256))
    return index
