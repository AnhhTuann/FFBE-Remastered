"""Backup restore logic.

Restores files from the backup repository to a target directory. Never
silently overwrites existing local files. Verifies SHA-256 after restore.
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


class BackupRestorer:
    """Restores files from a backup Git repository."""

    def __init__(
        self,
        backup_repo_url: str,
        backup_work_dir: str,
        remote_name: str = "origin",
    ) -> None:
        self.backup_repo_url = backup_repo_url
        self.backup_work_dir = backup_work_dir
        self.remote_name = remote_name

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
        overwrite: bool = False,
    ) -> Tuple[bool, Optional[str], str]:
        """Restore a single file from the backup repo.

        Returns ``(ok, error_message, actual_sha256)``.

        Never silently overwrites existing local files unless ``overwrite``
        is True.
        """
        dest = os.path.join(target_dir, relative_path)

        # Never overwrite existing file without explicit permission
        if os.path.exists(dest) and not overwrite:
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

        # Get file content from backup repo
        rc, content, err = self._run(["git", "show", f"HEAD:{relative_path}"], text=False)
        if rc != 0:
            return False, f"cannot read from backup repo: {err}", ""

        # Write atomically (raw bytes — no text encoding)
        tmp_path = dest + ".restore-tmp"
        try:
            os.makedirs(os.path.dirname(tmp_path) or ".", exist_ok=True)
            with open(tmp_path, "wb") as handle:
                handle.write(content)
            os.replace(tmp_path, dest)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}", ""

        # Verify SHA-256
        actual_sha = _sha256_file(dest)
        if actual_sha != expected_sha256:
            return False, f"SHA-256 mismatch after restore: {relative_path}", actual_sha

        return True, None, actual_sha

    def restore_snapshot(
        self,
        snapshot: Snapshot,
        target_dir: str,
        overwrite: bool = False,
    ) -> Tuple[bool, List[Dict[str, str]], int]:
        """Restore all eligible files from a snapshot.

        Returns ``(ok, failures, restored_bytes)``.
        """
        failures: List[Dict[str, str]] = []
        restored_bytes = 0

        for entry in snapshot.eligible_files():
            ok, err, actual_sha = self.restore_file(
                entry.relative_path, target_dir, entry.sha256, overwrite=overwrite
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

    def list_backup_files(self) -> List[str]:
        """List all files tracked in the backup repo HEAD."""
        rc, out, _ = self._run(["git", "ls-tree", "-r", "--name-only", "HEAD"])
        if rc != 0:
            return []
        return [line for line in out.splitlines() if line]
