"""Backup snapshot format and serialization.

Each snapshot records a complete point-in-time inventory of eligible files
for backup. Snapshots are written atomically and never contain credentials,
personal paths, or restricted third-party content.
"""

from __future__ import annotations

import hashlib
import json
import os
import subprocess
import uuid
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple


class SnapshotError(Exception):
    """Raised when a snapshot cannot be created or read."""


def _git_commit(repo_dir: str) -> str:
    """Return the current Git commit SHA, or empty string if unavailable."""
    try:
        result = subprocess.run(
            ["git", "-C", repo_dir, "rev-parse", "HEAD"],
            capture_output=True, text=True, timeout=10,
        )
        if result.returncode == 0:
            return result.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    return ""


def _sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


class FileEntry:
    """A single file entry in a snapshot."""

    def __init__(
        self,
        relative_path: str,
        size_bytes: int,
        sha256: str,
        classification: str,
        backup_eligible: bool,
        reason: Optional[str] = None,
    ) -> None:
        self.relative_path = relative_path
        self.size_bytes = size_bytes
        self.sha256 = sha256
        self.classification = classification
        self.backup_eligible = backup_eligible
        self.reason = reason

    def to_dict(self) -> Dict[str, Any]:
        return {
            "relative_path": self.relative_path,
            "size_bytes": self.size_bytes,
            "sha256": self.sha256,
            "classification": self.classification,
            "backup_eligible": self.backup_eligible,
            "reason": self.reason,
        }

    @classmethod
    def from_dict(cls, data: Dict[str, Any]) -> "FileEntry":
        return cls(
            relative_path=data["relative_path"],
            size_bytes=data["size_bytes"],
            sha256=data["sha256"],
            classification=data["classification"],
            backup_eligible=data.get("backup_eligible", False),
            reason=data.get("reason"),
        )


class Snapshot:
    """A versioned backup snapshot."""

    def __init__(
        self,
        snapshot_id: str,
        created_at: str,
        project_git_commit: str,
        source_provider: str,
        source_revision: str,
        manifest_sha256: str,
        files: List[FileEntry],
        backup_destination: str,
        status: str,
        authorization_status: Dict[str, Any],
        missing_or_blocked: List[Dict[str, str]],
        remote_commit: Optional[str] = None,
    ) -> None:
        self.snapshot_id = snapshot_id
        self.created_at = created_at
        self.project_git_commit = project_git_commit
        self.source_provider = source_provider
        self.source_revision = source_revision
        self.manifest_sha256 = manifest_sha256
        self.files = files
        self.backup_destination = backup_destination
        self.status = status
        self.authorization_status = authorization_status
        self.missing_or_blocked = missing_or_blocked
        self.remote_commit = remote_commit

    def to_dict(self) -> Dict[str, Any]:
        return {
            "snapshot_id": self.snapshot_id,
            "created_at": self.created_at,
            "project_git_commit": self.project_git_commit,
            "source_provider": self.source_provider,
            "source_revision": self.source_revision,
            "manifest_sha256": self.manifest_sha256,
            "files": [f.to_dict() for f in self.files],
            "backup_destination": self.backup_destination,
            "status": self.status,
            "authorization_status": self.authorization_status,
            "missing_or_blocked": self.missing_or_blocked,
            "remote_commit": self.remote_commit,
        }

    @classmethod
    def from_dict(cls, data: Dict[str, Any]) -> "Snapshot":
        return cls(
            snapshot_id=data["snapshot_id"],
            created_at=data["created_at"],
            project_git_commit=data["project_git_commit"],
            source_provider=data["source_provider"],
            source_revision=data["source_revision"],
            manifest_sha256=data["manifest_sha256"],
            files=[FileEntry.from_dict(f) for f in data.get("files", [])],
            backup_destination=data["backup_destination"],
            status=data["status"],
            authorization_status=data.get("authorization_status", {}),
            missing_or_blocked=data.get("missing_or_blocked", []),
            remote_commit=data.get("remote_commit"),
        )

    def eligible_files(self) -> List[FileEntry]:
        """Return files eligible for backup."""
        return [f for f in self.files if f.backup_eligible]

    def total_eligible_bytes(self) -> int:
        return sum(f.size_bytes for f in self.eligible_files())

    def eligible_count(self) -> int:
        return len(self.eligible_files())

    def to_json(self) -> str:
        return json.dumps(self.to_dict(), indent=2, ensure_ascii=False, sort_keys=True)

    def to_sanitized_dict(self) -> Dict[str, Any]:
        """Return a sanitized snapshot dict for remote storage.

        Excludes restricted/unknown-rights file entries and sensitive
        metadata. Only eligible files are included so the remote manifest
        never reveals restricted third-party content.
        """
        return {
            "snapshot_id": self.snapshot_id,
            "created_at": self.created_at,
            "project_git_commit": self.project_git_commit,
            "remote_commit": self.remote_commit,
            "source_provider": self.source_provider,
            "source_revision": self.source_revision,
            "manifest_sha256": self.manifest_sha256,
            "backup_destination": self.backup_destination,
            "status": self.status,
            "authorization_status": self.authorization_status,
            "eligible_count": self.eligible_count(),
            "total_eligible_bytes": self.total_eligible_bytes(),
            "files": [f.to_dict() for f in self.eligible_files()],
            "missing_or_blocked": self.missing_or_blocked,
        }

    def to_sanitized_json(self) -> str:
        return json.dumps(self.to_sanitized_dict(), indent=2, ensure_ascii=False, sort_keys=True)


def create_snapshot(
    repo_dir: str,
    manifest_path: str,
    backup_destination: str,
    authorization_status: Dict[str, Any],
    missing_or_blocked: List[Dict[str, str]],
    scanned_files: List[FileEntry],
    snapshot_id: Optional[str] = None,
    remote_commit: Optional[str] = None,
) -> Snapshot:
    """Create a new snapshot from scanned files.

    The snapshot is not written to disk by this function; call
    ``save_snapshot`` to persist it atomically.
    """
    manifest_sha256 = ""
    if os.path.isfile(manifest_path):
        manifest_sha256 = _sha256_file(manifest_path)

    source_provider = "elvlin"
    source_revision = "39"
    try:
        with open(manifest_path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
        source_provider = data.get("provider", source_provider)
        source_revision = str(data.get("revision", source_revision))
    except (OSError, json.JSONDecodeError):
        pass

    return Snapshot(
        snapshot_id=snapshot_id or str(uuid.uuid4()),
        created_at=datetime.now(timezone.utc).isoformat(),
        project_git_commit=_git_commit(repo_dir),
        source_provider=source_provider,
        source_revision=source_revision,
        manifest_sha256=manifest_sha256,
        files=scanned_files,
        backup_destination=backup_destination,
        status="planned",
        authorization_status=authorization_status,
        missing_or_blocked=missing_or_blocked,
        remote_commit=remote_commit,
    )


def save_snapshot(snapshot: Snapshot, path: str) -> Optional[str]:
    """Atomically save a snapshot to ``path``.

    Returns ``None`` on success or an error message string on failure.
    """
    try:
        os.makedirs(os.path.dirname(os.path.abspath(path)) or ".", exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(snapshot.to_json())
            handle.write("\n")
        os.replace(tmp, path)
        return None
    except OSError as exc:
        return f"{type(exc).__name__}: {exc}"


def load_snapshot(path: str) -> Tuple[Optional[Snapshot], Optional[str]]:
    """Load a snapshot from ``path``.

    Returns ``(snapshot, None)`` on success or ``(None, error_message)``.
    """
    if not os.path.isfile(path):
        return None, f"snapshot not found: {path}"
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
        return Snapshot.from_dict(data), None
    except (OSError, json.JSONDecodeError, KeyError, TypeError) as exc:
        return None, f"{type(exc).__name__}: {exc}"
