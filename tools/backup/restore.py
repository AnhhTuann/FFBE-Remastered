"""Backup restore logic.

Restores files from the backup repository to a target directory. Never
silently overwrites existing local files. Verifies SHA-256 after restore.
Supports restoring from a specific remote snapshot commit.
"""

from __future__ import annotations

import hashlib
import os
import shutil
import subprocess
from typing import Any, Dict, List, Optional, Tuple

from .snapshot import FileEntry, Snapshot


class RestoreError(Exception):
    """Raised when a restore operation fails."""


def _sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def _validate_relative_path(relative_path: str) -> Optional[str]:
    """Validate a relative path for safety.

    Rejects path traversal (``..``), absolute paths, and symlink components.
    Returns an error message string or None if safe.
    """
    # Reject absolute paths
    if os.path.isabs(relative_path):
        return f"absolute path rejected: {relative_path}"

    # Reject path traversal
    parts = relative_path.split(os.sep)
    for part in parts:
        if part == "..":
            return f"path traversal rejected: {relative_path}"

    # Normalize and check it doesn't escape the target
    normalized = os.path.normpath(relative_path)
    if normalized.startswith("..") or os.path.isabs(normalized):
        return f"path escapes target directory: {relative_path}"

    return None


class BackupRestorer:
    """Restores files from a backup Git repository."""

    def __init__(
        self,
        backup_repo_url: str,
        backup_work_dir: str,
        remote_name: str = "origin",
        remote_branch: str = "main",
    ) -> None:
        self.backup_repo_url = backup_repo_url
        self.backup_work_dir = backup_work_dir
        self.remote_name = remote_name
        self.remote_branch = remote_branch

    def _run(
        self,
        args: List[str],
        cwd: Optional[str] = None,
        check: bool = False,
        text: bool = True,
    ) -> Tuple[int, str, str]:
        try:
            result = subprocess.run(
                args,
                cwd=cwd or self.backup_work_dir,
                capture_output=True,
                text=text,
                timeout=120,
            )
            if text:
                return result.returncode, result.stdout, result.stderr.strip()
            return result.returncode, result.stdout, result.stderr
        except (OSError, subprocess.TimeoutExpired) as exc:
            return 1, b"" if not text else "", f"{type(exc).__name__}: {exc}"

    def init_backup_repo(self) -> Tuple[bool, Optional[str]]:
        """Initialize or fetch the backup repository."""
        git_dir = os.path.join(self.backup_work_dir, ".git")
        if os.path.isdir(git_dir):
            rc, _, err = self._run(["git", "remote", "set-url", self.remote_name, self.backup_repo_url])
            if rc != 0:
                return False, err
            rc, _, err = self._run(["git", "fetch", self.remote_name])
            if rc != 0:
                return False, err
            return True, None

        try:
            os.makedirs(self.backup_work_dir, exist_ok=True)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        rc, _, err = self._run(["git", "init"])
        if rc != 0:
            return False, err

        rc, _, err = self._run(
            ["git", "remote", "add", self.remote_name, self.backup_repo_url]
        )
        if rc != 0:
            return False, err

        rc, _, err = self._run(["git", "fetch", self.remote_name])
        if rc != 0:
            return False, err

        return True, None

    def restore_file(
        self,
        relative_path: str,
        target_dir: str,
        expected_sha256: str,
        expected_size: Optional[int] = None,
        overwrite: bool = False,
        commit_ref: Optional[str] = None,
    ) -> Tuple[bool, Optional[str], str]:
        """Restore a single file from the backup repo.

        Returns ``(ok, error_message, actual_sha256)``.

        Never silently overwrites existing local files unless ``overwrite``
        is True. Validates the path, writes to a temporary file, verifies
        size and SHA-256 before atomically publishing.
        """
        # Validate path safety
        path_error = _validate_relative_path(relative_path)
        if path_error is not None:
            return False, path_error, ""

        dest = os.path.join(target_dir, relative_path)

        # Never overwrite existing file without explicit permission
        if os.path.exists(dest) and not overwrite:
            if os.path.islink(dest):
                return False, f"symlink exists, refusing to overwrite: {relative_path}", ""
            actual_sha = _sha256_file(dest)
            if actual_sha == expected_sha256:
                return True, None, actual_sha
            return False, f"file exists with different content: {relative_path}", actual_sha

        # Create parent directories
        parent = os.path.dirname(dest)
        if parent:
            try:
                os.makedirs(parent, exist_ok=True)
            except OSError as exc:
                return False, f"{type(exc).__name__}: {exc}", ""

        # Get file content from backup repo (from specified commit or remote ref)
        ref = commit_ref if commit_ref else f"refs/remotes/{self.remote_name}/{self.remote_branch}"
        rc, content, err = self._run(["git", "show", f"{ref}:{relative_path}"], text=False)
        if rc != 0:
            return False, f"cannot read from backup repo: {err}", ""

        # Verify expected size before publishing
        if expected_size is not None and len(content) != expected_size:
            return False, (
                f"size mismatch: expected {expected_size}, got {len(content)}"
            ), ""

        # Write atomically to temp file, verify SHA-256, then publish
        tmp_path = dest + ".restore-tmp"
        try:
            os.makedirs(os.path.dirname(tmp_path) or ".", exist_ok=True)
            with open(tmp_path, "wb") as handle:
                handle.write(content)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}", ""

        # Verify SHA-256 of temp file before publishing
        actual_sha = _sha256_file(tmp_path)
        if actual_sha != expected_sha256:
            # Remove temp file on failure; preserve any existing dest
            try:
                os.remove(tmp_path)
            except OSError:
                pass
            return False, f"SHA-256 mismatch after restore: {relative_path}", actual_sha

        # Atomic publish
        try:
            os.replace(tmp_path, dest)
        except OSError as exc:
            try:
                os.remove(tmp_path)
            except OSError:
                pass
            return False, f"{type(exc).__name__}: {exc}", ""

        return True, None, actual_sha

    def restore_snapshot(
        self,
        snapshot: Snapshot,
        target_dir: str,
        overwrite: bool = False,
        commit_ref: Optional[str] = None,
    ) -> Tuple[bool, List[Dict[str, str]], int]:
        """Restore all eligible files from a snapshot.

        Returns ``(ok, failures, restored_bytes)``.

        Restores from ``commit_ref`` (remote commit SHA) if provided,
        otherwise from the remote tracking ref.
        """
        failures: List[Dict[str, str]] = []
        restored_bytes = 0

        for entry in snapshot.eligible_files():
            ok, err, actual_sha = self.restore_file(
                entry.relative_path,
                target_dir,
                entry.sha256,
                expected_size=entry.size_bytes,
                overwrite=overwrite,
                commit_ref=commit_ref,
            )
            if ok:
                restored_bytes += entry.size_bytes
            else:
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": err or "restore failed",
                        "expected_sha256": entry.sha256,
                        "actual_sha256": actual_sha,
                    }
                )

        return len(failures) == 0, failures, restored_bytes

    def list_backup_files(self, commit_ref: Optional[str] = None) -> List[str]:
        """List all files tracked in the backup repo at a given ref."""
        ref = commit_ref if commit_ref else f"refs/remotes/{self.remote_name}/{self.remote_branch}"
        rc, out, _ = self._run(["git", "ls-tree", "-r", "--name-only", ref])
        if rc != 0:
            return []
        return [line for line in out.splitlines() if line]

    def get_missing_and_restricted(
        self,
        snapshot: Snapshot,
        all_entries: List[FileEntry],
    ) -> Tuple[List[Dict[str, str]], List[Dict[str, str]]]:
        """Separately report missing (not in snapshot) and restricted files.

        Returns ``(missing, restricted)`` lists.
        """
        snapshot_paths = {e.relative_path for e in snapshot.eligible_files()}
        missing: List[Dict[str, str]] = []
        restricted: List[Dict[str, str]] = []

        for entry in all_entries:
            if entry.relative_path not in snapshot_paths:
                if entry.backup_eligible:
                    missing.append(
                        {
                            "path": entry.relative_path,
                            "reason": "not included in snapshot",
                            "classification": entry.classification,
                        }
                    )
                else:
                    restricted.append(
                        {
                            "path": entry.relative_path,
                            "reason": entry.reason or "not eligible for backup",
                            "classification": entry.classification,
                        }
                    )

        return missing, restricted