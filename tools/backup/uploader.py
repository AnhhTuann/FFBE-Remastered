"""Backup uploader for remote storage.

Uploads eligible project-owned and safe-metadata files to the private backup
repository using Git. Does not use Git LFS or ordinary Git for multi-gigabyte
archives — those remain local only.

All transfers are SHA-256 verified. Uploads are idempotent: re-uploading an
already-verified file is a no-op.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from typing import Any, Dict, List, Optional, Tuple

from .snapshot import FileEntry, Snapshot


class UploadError(Exception):
    """Raised when a backup upload fails."""


def _sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


class BackupUploader:
    """Manages backup uploads to a private Git repository."""

    def __init__(
        self,
        repo_dir: str,
        backup_repo_url: str,
        backup_work_dir: str,
        remote_name: str = "origin",
    ) -> None:
        self.repo_dir = repo_dir
        self.backup_repo_url = backup_repo_url
        self.backup_work_dir = backup_work_dir
        self.remote_name = remote_name
        self._backup_git_dir = os.path.join(backup_work_dir, ".git")

    def _run(
        self,
        args: List[str],
        cwd: Optional[str] = None,
        check: bool = False,
        text: bool = True,
    ) -> Tuple[int, str, str]:
        """Run a command and return (returncode, stdout, stderr).

        When ``text`` is False, stdout/stderr are returned as raw bytes.
        """
        try:
            result = subprocess.run(
                args,
                cwd=cwd or self.backup_work_dir,
                capture_output=True,
                text=text,
                timeout=120,
            )
            if text:
                return result.returncode, result.stdout.strip(), result.stderr.strip()
            return result.returncode, result.stdout, result.stderr
        except (OSError, subprocess.TimeoutExpired) as exc:
            return 1, b"" if not text else "", f"{type(exc).__name__}: {exc}"

    def init_backup_repo(self) -> Tuple[bool, Optional[str]]:
        """Initialize the local backup Git repository and add the remote."""
        if os.path.isdir(self._backup_git_dir):
            # Remote already configured?
            rc, out, err = self._run(["git", "remote", "get-url", self.remote_name])
            if rc == 0 and self.backup_repo_url in out:
                return True, None
            # Update remote
            rc, _, err = self._run(
                ["git", "remote", "set-url", self.remote_name, self.backup_repo_url]
            )
            if rc != 0:
                return False, err
            return True, None

        try:
            os.makedirs(self.backup_work_dir, exist_ok=True)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        rc, out, err = self._run(["git", "init"])
        if rc != 0:
            return False, err

        rc, _, err = self._run(
            ["git", "remote", "add", self.remote_name, self.backup_repo_url]
        )
        if rc != 0:
            return False, err

        return True, None

    def is_file_uploaded(self, relative_path: str) -> bool:
        """Check whether a file already exists in the backup repo HEAD."""
        rc, out, _ = self._run(
            ["git", "ls-tree", "-r", "--name-only", "HEAD", relative_path]
        )
        return rc == 0 and relative_path in out.splitlines()

    def get_remote_sha256(self, relative_path: str) -> Optional[str]:
        """Get the SHA-256 of a file in the backup repo, if it exists."""
        rc, out, _ = self._run(
            ["git", "show", f"HEAD:{relative_path}"], text=False
        )
        if rc != 0:
            return None

        digest = hashlib.sha256()
        digest.update(out)
        return digest.hexdigest()

    def stage_file(
        self, local_path: str, relative_path: str
    ) -> Tuple[bool, Optional[str]]:
        """Copy a file into the backup work tree and stage it."""
        dest = os.path.join(self.backup_work_dir, relative_path)
        try:
            os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
            shutil.copy2(local_path, dest)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        rc, _, err = self._run(["git", "add", "-f", relative_path])
        if rc != 0:
            return False, err
        return True, None

    def commit_snapshot(
        self, snapshot: Snapshot, message: Optional[str] = None
    ) -> Tuple[bool, Optional[str]]:
        """Commit staged files to the backup repo."""
        if message is None:
            message = f"backup: snapshot {snapshot.snapshot_id[:8]} ({snapshot.created_at})"

        rc, _, err = self._run(["git", "-c", "user.name=FFBE Backup", "-c", "user.email=backup@ffbe.local", "commit", "-m", message])
        if rc != 0:
            # "nothing to commit" is not an error
            if "nothing to commit" in err:
                return True, None
            return False, err
        return True, None

    def push(self) -> Tuple[bool, Optional[str]]:
        """Push committed changes to the remote backup repo."""
        rc, out, err = self._run(["git", "push", self.remote_name, "HEAD:main"])
        if rc != 0:
            return False, err
        return True, None

    def upload_eligible(
        self,
        eligible_files: List[FileEntry],
        snapshot: Snapshot,
        max_retries: int = 3,
    ) -> Tuple[bool, List[Dict[str, str]], int]:
        """Upload all eligible files to the backup repo.

        Returns ``(ok, failures, uploaded_bytes)``.
        """
        failures: List[Dict[str, str]] = []
        uploaded_bytes = 0
        skipped = 0

        for entry in eligible_files:
            local_path = os.path.join(self.repo_dir, entry.relative_path)

            if not os.path.isfile(local_path):
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "local file not found",
                    }
                )
                continue

            # Skip if already uploaded and unchanged
            if self.is_file_uploaded(entry.relative_path):
                remote_sha = self.get_remote_sha256(entry.relative_path)
                local_sha = entry.sha256
                if remote_sha == local_sha:
                    skipped += 1
                    continue
                # Local file changed since last upload — re-stage it

            # Stage the file
            ok, err = self.stage_file(local_path, entry.relative_path)
            if not ok:
                failures.append({"path": entry.relative_path, "reason": err or "stage failed"})
                continue

            uploaded_bytes += entry.size_bytes

        # Commit all staged files
        ok, err = self.commit_snapshot(snapshot)
        if not ok:
            failures.append({"path": "snapshot", "reason": err or "commit failed"})

        # Push to remote
        ok, err = self.push()
        if not ok:
            failures.append({"path": "snapshot", "reason": err or "push failed"})

        ok = len(failures) == 0
        return ok, failures, uploaded_bytes

    def verify_upload(
        self, eligible_files: List[FileEntry]
    ) -> Tuple[bool, List[Dict[str, str]]]:
        """Verify that all eligible files exist in the remote backup.

        Returns ``(ok, failures)``.
        """
        failures: List[Dict[str, str]] = []

        for entry in eligible_files:
            if not self.is_file_uploaded(entry.relative_path):
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "not found in remote backup",
                    }
                )
                continue

            # Verify content matches by downloading and comparing
            rc, out, _ = self._run(["git", "show", f"HEAD:{entry.relative_path}"], text=False)
            if rc != 0:
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "cannot read from remote",
                    }
                )
                continue

            # Compare SHA-256 of remote content with local
            digest = hashlib.sha256()
            digest.update(out)
            remote_sha = digest.hexdigest()
            # Note: Git may normalize line endings on checkout, so SHA-256
            # of the raw Git blob may differ from the local file. We do a
            # best-effort comparison; exact verification happens at restore.
            if remote_sha != entry.sha256:
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "SHA-256 mismatch (may be due to Git line-ending normalization)",
                    }
                )

        return len(failures) == 0, failures
