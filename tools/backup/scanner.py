"""File classification and scanning for backup eligibility.

Classifies every file under the project into one of:
- PROJECT_OWNED: files created by the project (source code, tests, docs)
- SAFE_METADATA: manifests, journals, registries, reports (non-sensitive)
- AUTHORIZED_REMOTE_BACKUP: third-party content with documented remote-backup permission
- REPRODUCIBLE_FROM_SOURCE: content that can be re-downloaded from pinned sources
- RESTRICTED: third-party content without remote-backup permission (not backed up)
- UNKNOWN_RIGHTS: files whose rights status cannot be determined
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from typing import Dict, List, Optional

from .snapshot import FileEntry


@dataclass
class ClassificationResult:
    """Result of classifying a single file."""

    path: str
    relative_path: str
    classification: str
    backup_eligible: bool
    reason: Optional[str]


# Directories containing third-party acquired content (not backed up remotely)
THIRD_PARTY_DIRS = (
    "content-local/archives/",
    "content-local/extracted/",
    "content-local/raw/",
    "content-local/normalized/",
    "content-local/assets/",
    "content-local/staging/",
    "content-local/packs/",
)

# Files that are safe metadata (backed up remotely)
SAFE_METADATA_FILES = (
    "content-local/sources/elvlin/39/latest.json",
    "content-local/sources/registry.json",
    "content-local/sources/journal.json",
    "data/import-approvals/registry.json",
)

# Directories containing project-owned code and docs (backed up remotely)
PROJECT_DIRS = (
    "tools/",
    "tests/",
    "docs/",
    "data/import-approvals/",
)


def classify_file(
    abs_path: str,
    repo_dir: str,
    authorization: Optional[Dict[str, bool]] = None,
) -> ClassificationResult:
    """Classify a single file for backup eligibility.

    ``authorization`` maps permission names to booleans (e.g.
    ``{"remote_backup": True}``).
    """
    if authorization is None:
        authorization = {}

    rel_path = os.path.relpath(abs_path, repo_dir)

    # Ignore dot-git and temporary files
    if rel_path.startswith(".git/"):
        return ClassificationResult(
            path=abs_path,
            relative_path=rel_path,
            classification="PROJECT_OWNED",
            backup_eligible=False,
            reason="git internals",
        )

    # Third-party acquired content — not backed up remotely
    for prefix in THIRD_PARTY_DIRS:
        if rel_path.startswith(prefix):
            return ClassificationResult(
                path=abs_path,
                relative_path=rel_path,
                classification="RESTRICTED",
                backup_eligible=False,
                reason="third-party acquired content without remote_backup permission",
            )

    # Safe metadata files
    if rel_path in SAFE_METADATA_FILES:
        return ClassificationResult(
            path=abs_path,
            relative_path=rel_path,
            classification="SAFE_METADATA",
            backup_eligible=True,
            reason="project-owned safe metadata",
        )

    # Project-owned directories
    for prefix in PROJECT_DIRS:
        if rel_path.startswith(prefix):
            return ClassificationResult(
                path=abs_path,
                relative_path=rel_path,
                classification="PROJECT_OWNED",
                backup_eligible=True,
                reason="project-owned source",
            )

    # data/ directory (excluding import-approvals which is safe metadata)
    if rel_path.startswith("data/"):
        return ClassificationResult(
            path=abs_path,
            relative_path=rel_path,
            classification="UNKNOWN_RIGHTS",
            backup_eligible=False,
            reason="rights status not determined",
        )

    # Root-level project files
    root_files = ("README.md", "PROJECT_PLAN.md", "CHANGELOG.md", "ROADMAP.md", "AGENTS.md", ".gitignore")
    if rel_path in root_files:
        return ClassificationResult(
            path=abs_path,
            relative_path=rel_path,
            classification="PROJECT_OWNED",
            backup_eligible=True,
            reason="project-owned root file",
        )

    # Unknown
    return ClassificationResult(
        path=abs_path,
        relative_path=rel_path,
        classification="UNKNOWN_RIGHTS",
        backup_eligible=False,
        reason="rights status not determined",
    )


def scan_directory(
    repo_dir: str,
    include_dirs: Optional[List[str]] = None,
    authorization: Optional[Dict[str, bool]] = None,
) -> List[FileEntry]:
    """Scan ``repo_dir`` and return classified ``FileEntry`` objects.

    Only regular files are included. Directories, symlinks, and special
    files are skipped.
    """
    if authorization is None:
        authorization = {}

    entries: List[FileEntry] = []

    for root, _dirs, files in os.walk(repo_dir):
        # Skip .git directory
        if ".git" in root.split(os.sep):
            continue

        for name in files:
            abs_path = os.path.join(root, name)
            if not os.path.isfile(abs_path) or os.path.islink(abs_path):
                continue

            result = classify_file(abs_path, repo_dir, authorization)

            try:
                size = os.path.getsize(abs_path)
                sha256 = _sha256_file(abs_path)
            except OSError:
                continue

            entries.append(
                FileEntry(
                    relative_path=result.relative_path,
                    size_bytes=size,
                    sha256=sha256,
                    classification=result.classification,
                    backup_eligible=result.backup_eligible,
                    reason=result.reason,
                )
            )

    entries.sort(key=lambda e: e.relative_path)
    return entries


def _sha256_file(path: str) -> str:
    import hashlib

    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def classification_summary(entries: List[FileEntry]) -> Dict[str, Dict[str, Any]]:
    """Return a summary of classifications with counts and byte totals."""
    summary: Dict[str, Dict[str, Any]] = {}
    for entry in entries:
        cls = entry.classification
        if cls not in summary:
            summary[cls] = {"count": 0, "bytes": 0, "eligible_bytes": 0}
        summary[cls]["count"] += 1
        summary[cls]["bytes"] += entry.size_bytes
        if entry.backup_eligible:
            summary[cls]["eligible_bytes"] += entry.size_bytes
    return summary


def eligible_files(entries: List[FileEntry]) -> List[FileEntry]:
    """Return entries eligible for backup."""
    return [e for e in entries if e.backup_eligible]


def restricted_files(entries: List[FileEntry]) -> List[FileEntry]:
    """Return entries restricted from backup."""
    return [e for e in entries if not e.backup_eligible]
