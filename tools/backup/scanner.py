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

import json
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

# Files that are safe metadata (backed up remotely). Explicit allowlist only:
# manifests, journals, registries and sanitized snapshot manifests for every
# authorized provider. Third-party payload data is never included.
SAFE_METADATA_FILES = (
    "content-local/sources/registry.json",
    "content-local/sources/journal.json",
    "content-local/sources/elvlin/39/latest.json",
    "content-local/sources/aenigmatic-gl/9572737/latest.json",
    "content-local/sources/aenigmatic-jp/ea7d9fa/latest.json",
    "content-local/sources/danugore/ce7d98a/latest.json",
    "content-local/sources/danugore/ce7d98a/gl_latest.json",
    "content-local/sources/danugore/ce7d98a/jp_latest.json",
    "content-local/sources/daddyraegen/manifest.json",
    "content-local/sources/daddyraegen/f82d603-integrity.json",
    "content-local/sources/daddyraegen/f82d603-sha256.json",
    "data/import-approvals/registry.json",
)

# Note: ``content-local/sources/backup-journal.json`` is intentionally NOT
# eligible — it is mutated during every backup run (operation records), so a
# snapshot of it can never match the remote copy. Remote discovery uses the
# sanitized snapshot manifests and recovery-index.json instead.

# Glob-style suffix/prefix rules for safe metadata. Intentionally EMPTY:
# local snapshot manifests under ``content-local/sources/snapshots/`` are
# excluded from the payload so backups cannot recursively upload
# snapshot-of-snapshot metadata. The remote repository keeps its own
# sanitized snapshot manifests and recovery index, written by the
# uploader; local snapshots remain on disk for journal/recovery-index
# construction only. Provider recovery manifests stay eligible via the
# explicit SAFE_METADATA_FILES allowlist above.
SAFE_METADATA_PATTERNS: tuple = ()

# Directories containing project-owned code and docs (backed up remotely)
PROJECT_DIRS = (
    "tools/",
    "tests/",
    "docs/",
    "data/import-approvals/",
)

# File name patterns that are never backed up, even inside project-owned dirs
EXCLUDED_NAME_PATTERNS = (
    "__pycache__",
    ".pyc",
    ".pyo",
    ".env",
    ".pem",
    ".key",
    ".keystore",
    ".token",
    ".secret",
    ".tmp",
    ".log",
    ".cache",
)

# Directory path prefixes that are never backed up
EXCLUDED_DIR_PREFIXES = (
    ".backup-work/",
    ".git/",
    "__pycache__/",
    ".cache/",
    ".mypy_cache/",
    ".pytest_cache/",
    ".venv/",
    "venv/",
)


def _is_excluded(rel_path: str) -> bool:
    """Return True if ``rel_path`` matches an exclusion pattern.

    Exclusions apply regardless of directory, so files inside tools/,
    tests/, or docs/ are not automatically backed up if they match.
    """
    # Check directory prefixes
    parts = rel_path.split(os.sep)
    for i in range(len(parts)):
        prefix = os.sep.join(parts[: i + 1]) + os.sep
        if prefix in EXCLUDED_DIR_PREFIXES:
            return True

    # Check file name patterns (suffix match)
    lower = rel_path.lower()
    for pattern in EXCLUDED_NAME_PATTERNS:
        if lower.endswith(pattern):
            return True

    return False


def _matches_safe_metadata_pattern(rel_path: str) -> bool:
    """Return True if ``rel_path`` matches a safe-metadata glob pattern.

    ``*`` never crosses a path separator, so patterns only match within a
    single directory level unless ``**`` is used. Only the patterns in
    ``SAFE_METADATA_PATTERNS`` apply.
    """
    normalized = rel_path.replace(os.sep, "/")
    for pattern in SAFE_METADATA_PATTERNS:
        if _glob_match(normalized, pattern):
            return True
    return False


def _glob_match(path: str, pattern: str) -> bool:
    """Match ``path`` against ``pattern`` where ``*`` stays within one segment."""
    path_parts = path.split("/")
    pattern_parts = pattern.split("/")

    def match(pi: int, si: int) -> bool:
        if pi == len(pattern_parts):
            return si == len(path_parts)
        if pattern_parts[pi] == "**":
            return any(match(pi + 1, k) for k in range(si, len(path_parts) + 1))
        if si == len(path_parts):
            return False
        segment = pattern_parts[pi]
        if segment == "*":
            return match(pi + 1, si + 1)
        # Segment may contain '*' wildcards within the name
        import fnmatch

        if not fnmatch.fnmatchcase(path_parts[si], segment):
            return False
        return match(pi + 1, si + 1)

    return match(0, 0)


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

    # Never back up excluded files (credentials, caches, temp, backup work dir)
    if _is_excluded(rel_path):
        return ClassificationResult(
            path=abs_path,
            relative_path=rel_path,
            classification="EXCLUDED",
            backup_eligible=False,
            reason="excluded from backup (credential, cache, temp, or backup work dir)",
        )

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

    # Safe metadata files (explicit allowlist + validated patterns)
    if rel_path in SAFE_METADATA_FILES or _matches_safe_metadata_pattern(rel_path):
        return ClassificationResult(
            path=abs_path,
            relative_path=rel_path,
            classification="SAFE_METADATA",
            backup_eligible=True,
            reason="project-owned safe metadata",
        )

    # Project-owned directories (only after exclusions above)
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


# Substrings that disqualify a "safe metadata" file: anything resembling a
# credential, private key or live secret must never enter the backup
# payload even if it sits on an allowlisted path.
_FORBIDDEN_METADATA_KEYS = (
    b'"password"',
    b'"passwd"',
    b'"secret"',
    b'"private_key"',
    b'"api_key"',
    b'"apikey"',
    b'"access_token"',
    b'"auth_token"',
    b'"credential"',
    b'"authorization"',
    b'"BEGIN PRIVATE KEY"',
    b'"BEGIN RSA PRIVATE KEY"',
    b'"BEGIN OPENSSH PRIVATE KEY"',
)

# Files larger than this get a cheaper structural check instead of a full
# JSON parse (keeps scans fast on very large integrity inventories).
_METADATA_FULL_PARSE_LIMIT = 64 * 1024 * 1024


def _metadata_content_valid(abs_path: str) -> bool:
    """Validate safe-metadata content, not just the filename.

    Requires JSON-shaped content and rejects payloads containing
    credential-like keys or private-key material.
    """
    try:
        size = os.path.getsize(abs_path)
        with open(abs_path, "rb") as handle:
            data = handle.read()
    except OSError:
        return False
    stripped = data.strip()
    if not stripped or stripped[:1] not in (b"{", b"[") or stripped[-1:] not in (b"}", b"]"):
        return False
    lowered_keys = [k.lower() for k in _FORBIDDEN_METADATA_KEYS]
    for needle in lowered_keys:
        if needle in data.lower():
            return False
    if size <= _METADATA_FULL_PARSE_LIMIT:
        try:
            parsed = json.loads(data.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return False
        if not isinstance(parsed, (dict, list)):
            return False
        # Deep key scan (bounded) for credential-like field names.
        stack = [parsed]
        depth_guard = 0
        while stack and depth_guard < 200000:
            depth_guard += 1
            node = stack.pop()
            if isinstance(node, dict):
                for key, value in node.items():
                    if isinstance(key, str):
                        kl = key.lower()
                        if any(
                            bad in kl
                            for bad in (
                                "password", "passwd", "secret", "private_key",
                                "api_key", "apikey", "access_token",
                                "auth_token", "credential",
                            )
                        ):
                            return False
                    stack.append(value)
            elif isinstance(node, list):
                stack.extend(node)
    return True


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

            if result.classification == "SAFE_METADATA" and not _metadata_content_valid(abs_path):
                result = ClassificationResult(
                    path=result.path,
                    relative_path=result.relative_path,
                    classification="SAFE_METADATA",
                    backup_eligible=False,
                    reason="safe-metadata content validation failed",
                )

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
